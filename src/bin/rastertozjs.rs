use hp1020_driver::{raster,zjs};
use std::io::{self,BufReader,BufWriter,Read};
fn opt<'a>(s:&'a str,k:&str)->Option<&'a str>{s.split_whitespace().find_map(|x|{let(a,b)=x.split_once('=').unwrap_or((x,"true"));a.eq_ignore_ascii_case(k).then_some(b)})}
fn run()->io::Result<u32>{let a:Vec<String>=std::env::args().collect();if a.len()<6||a.len()>7{eprintln!("Usage: rastertozjs job user title copies options [file]");std::process::exit(1)}
let o=&a[5];let density=opt(o,"PrintDensity").and_then(|v|v.parse().ok()).unwrap_or(3u32).clamp(1,5);let eco=opt(o,"EconoMode").is_some_and(|v|matches!(v.to_ascii_lowercase().as_str(),"true"|"on"|"yes"));
let input:Box<dyn Read>=match a.get(6){Some(p)=>Box::new(std::fs::File::open(p)?),None=>Box::new(io::stdin().lock())};let mut r=raster::Reader::new(BufReader::with_capacity(1<<20,input))?;
let out=BufWriter::with_capacity(1<<20,io::stdout().lock());let mut w=zjs::Writer::start(out,zjs::JobOptions{density,economode:eco,timestamp:hp1020_driver::timestamp()})?;let mut pages=0;
while let Some(p)=r.next_page()?{let h=&p.header;pages+=1;if h.hw_resolution[0]!=600||h.hw_resolution[1]!=600{eprintln!("WARNING: unexpected raster resolution")}
w.page(&zjs::PageInfo{width:h.width,height:h.height,paper:zjs::paper_code(&h.page_size_name,h.page_size[0],h.page_size[1]),copies:1,resolution:h.hw_resolution[0]},&p.bitmap,p.stride)?;eprintln!("PAGE: {pages} 1");}w.finish()?;Ok(pages)}
fn main(){match run(){Ok(n)=>eprintln!("INFO: rastertozjs: {n} page(s)"),Err(e)=>{eprintln!("ERROR: rastertozjs: {e}");std::process::exit(1)}}}
