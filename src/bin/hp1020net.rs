use hp1020_driver::firmware::wrap_apple_acl;
use std::{env, fs::File, io::{self, Read, Write}, net::{SocketAddr, TcpStream, ToSocketAddrs}, path::PathBuf, thread, time::Duration};

const CONNECT_TIMEOUT: Duration = Duration::from_secs(10);
const WRITE_TIMEOUT: Duration = Duration::from_secs(180);
// foo2zjs documents the HP 1020 firmware load as taking about five seconds.
const FIRMWARE_SETTLE: Duration = Duration::from_secs(5);

fn address() -> io::Result<SocketAddr> {
    let u = env::var("DEVICE_URI").unwrap_or_default();
    let a = u.strip_prefix("hp1020net://").ok_or_else(|| io::Error::new(
        io::ErrorKind::InvalidInput, "DEVICE_URI must be hp1020net://HOST:PORT"
    ))?.split(['/','?','#']).next().unwrap_or("");
    let (h, p) = if a.starts_with('[') {
        let e = a.find(']').ok_or_else(|| io::Error::new(io::ErrorKind::InvalidInput, "bad IPv6 URI"))?;
        (&a[1..e], a.get(e+1..).and_then(|x| x.strip_prefix(':')).unwrap_or("9100"))
    } else {
        match a.rsplit_once(':') {
            Some((h,p)) if !h.is_empty() => (h,p),
            _ => (a,"9100")
        }
    };
    let p: u16 = p.parse().map_err(|_| io::Error::new(io::ErrorKind::InvalidInput, "invalid port"))?;
    (h,p).to_socket_addrs()?.next().ok_or_else(|| io::Error::new(io::ErrorKind::NotFound, "host unresolved"))
}

fn connect(a: SocketAddr) -> io::Result<TcpStream> {
    let s = TcpStream::connect_timeout(&a, CONNECT_TIMEOUT)?;
    s.set_write_timeout(Some(WRITE_TIMEOUT))?;
    Ok(s)
}

fn send<R: Read>(s: &mut TcpStream, mut r: R) -> io::Result<u64> {
    let mut b = [0u8; 65536];
    let mut n = 0;
    loop {
        let k = r.read(&mut b)?;
        if k == 0 { break; }
        s.write_all(&b[..k])?;
        n += k as u64;
    }
    s.flush()?;
    let _ = s.shutdown(std::net::Shutdown::Write);
    Ok(n)
}

fn firmware(a: SocketAddr) -> io::Result<()> {
    if env::var("HP1020_SKIP_FIRMWARE").ok().as_deref() == Some("1") {
        eprintln!("INFO: firmware transfer skipped by HP1020_SKIP_FIRMWARE=1");
        return Ok(());
    }
    let p = env::var_os("HP1020_ACL_PATH").map(PathBuf::from).unwrap_or_else(|| PathBuf::from(
        "/Library/Printers/hp/laserjet/hplaserjetzjs.bundle/Contents/Resources/hp1020.acl"
    ));
    let acl = std::fs::read(&p).map_err(|e| io::Error::new(
        e.kind(), format!("cannot read Apple ACL firmware {}: {e}", p.display())
    ))?;
    let download = wrap_apple_acl(&acl)?;
    let mut s = connect(a)?;
    let n = send(&mut s, io::Cursor::new(download))?;
    drop(s);
    eprintln!("INFO: sent {n} bytes of Apple ACL firmware; allowing 5 seconds to initialize");
    thread::sleep(FIRMWARE_SETTLE);
    Ok(())
}

fn main() {
    let args: Vec<String> = env::args().collect();
    if args.len() == 1 {
        eprintln!("ERROR: add hp1020net://HOST:PORT in CUPS");
        std::process::exit(1);
    }
    if args.len() < 6 || args.len() > 7 {
        eprintln!("Usage: hp1020net job user title copies options [file]");
        std::process::exit(1);
    }
    let dest = match address() {
        Ok(x) => x,
        Err(e) => { eprintln!("ERROR: {e}"); std::process::exit(1); }
    };
    let input: Box<dyn Read> = match args.get(6) {
        Some(p) => match File::open(p) {
            Ok(x) => Box::new(x),
            Err(e) => { eprintln!("ERROR: {e}"); std::process::exit(1); }
        },
        None => Box::new(io::stdin().lock())
    };
    if let Err(e) = firmware(dest) {
        eprintln!("ERROR: firmware initialization: {e}");
        std::process::exit(4);
    }
    match connect(dest).and_then(|mut s| send(&mut s, input)) {
        Ok(n) => eprintln!("INFO: sent {n} ZjStream bytes"),
        Err(e) => { eprintln!("ERROR: TCP print: {e}"); std::process::exit(1); }
    }
}
