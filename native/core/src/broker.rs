//! Per-runtime FIFO ownership shared by Chat and Agent. No tools or filesystem access.
use crate::records;
use serde_json::{json, Value};
use std::{
    collections::{HashMap, VecDeque},
    sync::{Condvar, Mutex, OnceLock},
    time::{Duration, Instant},
};
struct Active {
    id: String,
    cancelled: bool,
}
#[derive(Default)]
struct Queue {
    active: Option<Active>,
    pending: VecDeque<String>,
}
#[derive(Default)]
struct State {
    groups: HashMap<String, Queue>,
}
static STATE: OnceLock<(Mutex<State>, Condvar)> = OnceLock::new();
fn shared() -> &'static (Mutex<State>, Condvar) {
    STATE.get_or_init(|| (Mutex::new(State::default()), Condvar::new()))
}
fn status(state: &State, scope: &str, ticket: &str) -> &'static str {
    if let Some(queue) = state.groups.get(scope) {
        if let Some(active) = &queue.active {
            if active.id == ticket {
                return if active.cancelled {
                    "cancelled"
                } else {
                    "active"
                };
            }
        }
        if queue.pending.iter().any(|id| id == ticket) {
            return "queued";
        }
    }
    "cancelled"
}
pub fn dispatch(v: &Value) -> Result<Value, String> {
    let op = v["op"].as_str().ok_or("missing_op")?;
    if op == "broker.scope" {
        return Ok(json!(records::random_id("broker-")?));
    }
    let scope = v["scope"].as_str().ok_or("broker_scope_missing")?;
    records::component(scope)?;
    let (mutex, changed) = shared();
    let mut state = mutex.lock().map_err(|_| "broker_lock_failed")?;
    if op == "broker.enqueue" {
        let count: usize = state
            .groups
            .values()
            .map(|q| q.pending.len() + usize::from(q.active.is_some()))
            .sum();
        if count >= 1024 || !state.groups.contains_key(scope) && state.groups.len() >= 128 {
            return Err("broker_queue_limit".into());
        }
        let id = records::random_id("turn-")?;
        let queue = state.groups.entry(scope.to_owned()).or_default();
        if queue.active.is_none() {
            queue.active = Some(Active {
                id: id.clone(),
                cancelled: false,
            });
        } else {
            queue.pending.push_back(id.clone());
        }
        changed.notify_all();
        return Ok(json!(id));
    }
    let ticket = v["ticket"].as_str().ok_or("broker_ticket_missing")?;
    records::component(ticket)?;
    match op {
        "broker.wait" => {
            let deadline = Instant::now() + Duration::from_millis(250);
            loop {
                let current = status(&state, scope, ticket);
                if current != "queued" || Instant::now() >= deadline {
                    return Ok(json!(current));
                }
                let remaining = deadline.saturating_duration_since(Instant::now());
                state = changed
                    .wait_timeout(state, remaining)
                    .map_err(|_| "broker_lock_failed")?
                    .0;
            }
        }
        "broker.cancel" | "broker.release" => {
            if let Some(queue) = state.groups.get_mut(scope) {
                if queue.active.as_ref().is_some_and(|a| a.id == ticket) {
                    if op == "broker.cancel" {
                        // Keep ownership until the transport has actually stopped and releases.
                        queue.active.as_mut().unwrap().cancelled = true;
                    } else {
                        queue.active = queue.pending.pop_front().map(|id| Active {
                            id,
                            cancelled: false,
                        });
                    }
                } else {
                    queue.pending.retain(|id| id != ticket);
                }
                if queue.active.is_none() && queue.pending.is_empty() {
                    state.groups.remove(scope);
                }
            }
            changed.notify_all();
            Ok(json!(true))
        }
        _ => Err("unknown_operation".into()),
    }
}
