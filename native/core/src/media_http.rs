//! Bounded JSON transport for user-configured multimedia engines.
use serde_json::{json,Value};
use std::{collections::HashMap,sync::{Arc,Mutex,OnceLock,atomic::{AtomicBool,Ordering}},time::Duration};
use tokio::sync::Notify;
struct State{done:bool,result:Value,error:Option<String>}
struct Job{cancelled:AtomicBool,wake:Notify,state:Mutex<State>}
static JOBS:OnceLock<Mutex<HashMap<String,Arc<Job>>>>=OnceLock::new();
fn jobs()->&'static Mutex<HashMap<String,Arc<Job>>>{JOBS.get_or_init(Default::default)}
fn url(text:&str,base:bool)->Result<reqwest::Url,String>{
    let url=reqwest::Url::parse(text.trim()).map_err(|_|"media_address")?;
    if !matches!(url.scheme(),"http"|"https") || url.host_str().is_none() || !url.username().is_empty() || url.password().is_some() || url.fragment().is_some() || (base && url.query().is_some()) || url.as_str().len()>16384{return Err("media_address".into());}Ok(url)
}
impl Job{async fn cancelled(&self){while !self.cancelled.load(Ordering::Acquire){self.wake.notified().await;}}}
async fn run(job:&Job,v:&Value)->Result<Value,String>{
    if job.cancelled.load(Ordering::Acquire){return Err("media_cancelled".into());}
    let endpoint=url(v["url"].as_str().ok_or("media_address")?,false)?;
    let method=match v["method"].as_str(){Some("GET")=>reqwest::Method::GET,Some("POST")=>reqwest::Method::POST,Some("DELETE")=>reqwest::Method::DELETE,_=>return Err("media_method".into())};
    let client=reqwest::Client::builder().no_proxy().referer(false).redirect(reqwest::redirect::Policy::none()).connect_timeout(Duration::from_secs(15)).timeout(Duration::from_secs(300)).pool_max_idle_per_host(0).build().map_err(|_|"media_client")?;
    let mut request=client.request(method,endpoint).header("Accept-Encoding","identity");
    if !v["body"].is_null(){let body=serde_json::to_vec(&v["body"]).map_err(|_|"media_json")?;if body.len()>4_000_000{return Err("media_body_limit".into());}request=request.header("Content-Type","application/json").body(body);}
    let mut response=tokio::select!{biased;_=job.cancelled()=>return Err("media_cancelled".into()),result=request.send()=>result.map_err(|_|"media_network")?};
    if !response.status().is_success(){return Err(format!("media_http_{}",response.status().as_u16()));}
    if response.headers().get("content-encoding").is_some_and(|s|s!="identity"){return Err("media_encoding".into());}
    let mut bytes=Vec::new();
    loop {
        let chunk=tokio::select!{biased;_=job.cancelled()=>return Err("media_cancelled".into()),result=tokio::time::timeout(Duration::from_secs(45),response.chunk())=>result.map_err(|_|"media_timeout")?.map_err(|_|"media_network")?};
        let Some(chunk)=chunk else{break;};
        if bytes.len()+chunk.len()>16*1024*1024{return Err("media_output_limit".into());}bytes.extend_from_slice(&chunk);
    }
    if bytes.is_empty(){Ok(json!({}))}else{serde_json::from_slice(&bytes).map_err(|_|"media_json".into())}
}
pub fn dispatch(v:&Value)->Result<Value,String>{
    match v["op"].as_str(){
        Some("mediaHttp.validate")=>{let url=url(v["address"].as_str().ok_or("media_address")?,true)?;Ok(json!(url.as_str().strip_suffix('/').unwrap_or(url.as_str())))},
        Some("mediaHttp.start")=>{
            if v["allowed"]!=true{return Err("network_disabled".into());}
            url(v["url"].as_str().ok_or("media_address")?,false)?;
            let mut random=[0u8;16];getrandom::getrandom(&mut random).map_err(|_|"media_random")?;let id=format!("{:032x}",u128::from_be_bytes(random));
            let job=Arc::new(Job{cancelled:AtomicBool::new(false),wake:Notify::new(),state:Mutex::new(State{done:false,result:Value::Null,error:None})});
            let mut registry=jobs().lock().map_err(|_|"media_state")?;
            if registry.len()>=16{return Err("media_busy".into());}if registry.contains_key(&id){return Err("media_random".into());}
            registry.insert(id.clone(),job.clone());drop(registry);let input=v.clone();
            if std::thread::Builder::new().name("zaskia-media-http".into()).spawn(move||{
                let result=std::panic::catch_unwind(std::panic::AssertUnwindSafe(||crate::download_transport::runtime()?.block_on(run(&job,&input)))).unwrap_or_else(|_|Err("media_worker".into()));
                let mut state=job.state.lock().unwrap_or_else(|e|e.into_inner());match result{Ok(value)=>state.result=value,Err(error)=>state.error=Some(error)}state.done=true;
            }).is_err(){jobs().lock().map_err(|_|"media_state")?.remove(&id);return Err("media_worker".into());}
            Ok(json!({"id":id}))
        },
        Some(op @ ("mediaHttp.poll"|"mediaHttp.cancel"|"mediaHttp.release"))=>{
            let id=v["id"].as_str().ok_or("media_state")?;let mut registry=jobs().lock().map_err(|_|"media_state")?;let job=registry.get(id).ok_or("media_state")?.clone();
            if op=="mediaHttp.cancel"{job.cancelled.store(true,Ordering::Release);job.wake.notify_one();return Ok(Value::Null);}
            let state=job.state.lock().map_err(|_|"media_state")?;
            if op=="mediaHttp.release"{if !state.done{return Err("media_busy".into());}registry.remove(id);return Ok(Value::Null);}
            Ok(json!({"done":state.done,"result":state.result,"error":state.error}))
        },
        _=>Err("unknown_operation".into()),
    }
}
