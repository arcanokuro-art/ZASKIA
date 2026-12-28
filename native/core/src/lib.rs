//! Application services. No Flutter types, model weights or GPU dependencies.
pub mod agent_archive;
pub mod agent_library;
pub mod agent_protocol;
pub mod agent_run;
pub mod agent_state;
pub mod app_files;
pub mod app_records;
pub mod assistants;
pub mod backup;
pub mod backup_coordinator;
pub mod broker;
pub mod compatibility;
pub mod context;
pub mod conversation_export;
pub mod document_files;
pub mod documents;
pub mod download_queue;
pub mod download_transport;
pub mod engine_process;
pub mod engine_release;
pub mod engine_storage;
pub mod hardware;
pub mod library;
pub mod mcp_protocol;
pub mod mcp_transport;
pub mod measurements;
pub mod media_http;
pub mod media_protocol;
pub mod media_store;
mod media_upload;
pub mod media_workflow;
pub mod model_storage;
pub mod models;
pub mod native_engine;
pub mod ollama;
pub mod pdf;
mod persistence;
pub mod preferences;
pub mod private_storage;
mod process_job;
pub mod providers;
pub mod records;
pub mod sandbox;
pub mod starter_catalog;
pub mod tool_policy;
pub mod transfer;
pub mod uninstall;
pub mod updates;
pub mod workspace;
use serde_json::{json, Value};

pub fn dispatch(request: Value) -> Result<Value, String> {
    let text = |key: &str| {
        request[key]
            .as_str()
            .ok_or_else(|| format!("missing_{key}"))
    };
    match text("op")? {
        op if op.starts_with("appFiles.") => app_files::dispatch(&request),
        op if op.starts_with("conversation.") => conversation_export::dispatch(&request),
        op if op.starts_with("uninstall.") => uninstall::dispatch(&request),
        "engineRelease.inspect" => engine_release::dispatch(&request),
        op if op.starts_with("engineProcess.") => engine_process::dispatch(&request),
        op if op.starts_with("engineStorage.") => engine_storage::dispatch(&request),
        op if op.starts_with("mediaProtocol.") => media_protocol::dispatch(&request),
        op if op.starts_with("mediaHttp.") => media_http::dispatch(&request),
        op if op.starts_with("starter.") => starter_catalog::dispatch(&request),
        op if op.starts_with("updates.") => updates::dispatch(&request),
        op if op.starts_with("workflow.") => media_workflow::dispatch(&request),
        op if op.starts_with("mediaStore.") => media_store::dispatch(&request),
        op if op.starts_with("metrics.") || op.starts_with("benchmark.") => {
            measurements::dispatch(&request)
        }
        op if op.starts_with("benchmarks.") || op.starts_with("diagnostics.") => {
            app_records::dispatch(&request)
        }
        op if op.starts_with("hardware.") => hardware::dispatch(&request),
        op if op.starts_with("documentFiles.") => document_files::dispatch(&request),
        op if op.starts_with("backupService.") => backup_coordinator::dispatch(&request),
        op if op.starts_with("backups.") => backup::dispatch(&request),
        op if op.starts_with("runtime.") => ollama::settings(&request),
        op if op.starts_with("ollama.") => ollama::dispatch(&request),
        op if op.starts_with("agentRun.") => agent_run::dispatch(&request),
        op if op.starts_with("agentState.") => agent_state::dispatch(&request),
        op if op.starts_with("transfer.") => transfer::dispatch(&request),
        op if op.starts_with("broker.") => broker::dispatch(&request),
        op if op.starts_with("catalog.") || op.starts_with("downloads.") => {
            private_storage::dispatch(&request)
        }
        op if op.starts_with("agentArchive.") => agent_archive::dispatch(&request),
        op if op.starts_with("agentLibrary.") => agent_library::dispatch(&request),
        op if op.starts_with("projects.") || op.starts_with("tasks.") => {
            records::dispatch(&request)
        }
        "settings.defaults" => Ok(preferences::defaults()),
        "settings.validate" => preferences::validate(&request["settings"]),
        "settings.profile" => Ok(preferences::profile(text("id")?)),
        "settings.read" => preferences::read(std::path::Path::new(text("path")?)),
        "settings.save" => {
            preferences::save(std::path::Path::new(text("path")?), &request["settings"])
        }
        "assistants.defaults" => Ok(assistants::defaults()),
        "assistants.validate" => assistants::validate(&request["profiles"]),
        "assistants.read" => assistants::read(std::path::Path::new(text("path")?)),
        "assistants.save" => {
            assistants::save(std::path::Path::new(text("path")?), &request["profiles"])
        }
        "assistants.merge" => assistants::merge(&request["existing"], &request["incoming"]),
        "agent.decision" => agent_protocol::decision(text("text")?),
        op if op.starts_with("sandbox.") => sandbox::dispatch(&request),
        op if op.starts_with("modelStorage.") => model_storage::dispatch(&request),
        op if op.starts_with("downloadQueue.") => download_queue::dispatch(&request),
        op if op.starts_with("workspace.") => workspace::dispatch(&request),
        op if op.starts_with("mcpHttp.") => mcp_transport::dispatch(&request),
        op if op.starts_with("mcp.") => mcp_protocol::dispatch(&request),
        "tools.identifier" | "tools.approvalRequired" | "tools.output" => {
            tool_policy::dispatch(&request)
        }
        "tools.validate" => agent_protocol::dispatch(&request),
        "native.load" => native_engine::load(&request),
        "native.isLoaded" => Ok(json!(native_engine::is_loaded())),
        "native.status" => Ok(native_engine::status()),
        "native.unload" => native_engine::unload(),
        "native.start" => native_engine::start(&request),
        "native.stop" => native_engine::stop(),
        "version" => Ok(
            json!({"abi":1,"services":["models.inspect","context.build","search.contains","providers.models","providers.start","providers.poll","providers.cancel"]}),
        ),
        "library.scan" => library::scan(&request),
        "documents.context" => documents::context(&request),
        "documents.cited" => documents::cited(&request),
        "documents.pdf" => pdf::read(&request),
        "documents.words" => documents::words(text("text")?),
        "documents.chunk" => documents::chunk(&request),
        "documents.retrieve" => documents::retrieve(&request),
        "models.inspect" => models::inspect(std::path::Path::new(text("path")?)),
        "models.assess" => compatibility::assess(&request),
        "models.estimate" => Ok(json!(compatibility::estimate(
            request["bytes"].as_u64().ok_or("invalid_model_size")?,
            request["context"].as_u64().ok_or("invalid_context")?
        ))),
        "context.build" => context::build(&request),
        "context.cost" => Ok(json!(context::cost(text("text")?))),
        "search.contains" => Ok(json!(text("text")?
            .to_lowercase()
            .contains(&text("query")?.to_lowercase()))),
        "providers.diagnostics" => Ok(providers::diagnostics()),
        "providers.models" => providers::models(&request),
        "providers.start" => {
            let mut request = request;
            request
                .as_object_mut()
                .ok_or("invalid_request")?
                .remove("nativeSchema");
            providers::start(&request)
        }
        "providers.poll" => providers::poll(&request),
        "providers.cancel" => providers::cancel(&request),
        _ => Err("unknown_operation".into()),
    }
}

pub fn parse_request(text: &str) -> Result<Value, String> {
    serde_json::from_str(text).map_err(|_| "invalid_request_json".into())
}
pub fn envelope(result: std::thread::Result<Result<Value, String>>) -> String {
    match result {
        Ok(Ok(data)) => json!({"ok":true,"data":data}),
        Ok(Err(code)) => json!({"ok":false,"error":code}),
        Err(_) => json!({"ok":false,"error":"core_failed"}),
    }
    .to_string()
}
