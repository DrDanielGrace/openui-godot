class_name OpenUIGatewayClient
extends Node

## Zero-bridge pure-Godot-4 OpenAI-compatible SSE chat-completions streamer.
## Polled via HTTPClient inside _process() — no Node/Python bridge.
##
## Key resolution order (first found wins):
##   THESYS_API_KEY  -> https://api.thesys.dev/v1/chat/completions
##   NEBIUS_API_KEY  -> https://api.tokenfactory.nebius.com/v1/chat/completions
##   OPENAI_API_KEY  -> https://api.openai.com/v1/chat/completions
##   OLLAMA_URL      -> local Ollama (no key needed)
## Keys come from .env (project root) or OS environment — never committed.

signal chunk_received(delta: String)
signal stream_finished(ok: bool)
signal stream_error(msg: String)

var http = HTTPClient.new()
var _connected = false
var _streaming = false
var _buf = ""
var _sse_buf = ""
var url = ""
var api_key = ""
var model = ""
var system_prompt = ""


func _ready() -> void:
	set_process(false)


func load_env() -> void:
	var env = {}
	var f = FileAccess.open("res://.env", FileAccess.READ)
	if f == null:
		f = FileAccess.open("user://.env", FileAccess.READ)
	if f != null:
		while not f.eof_reached():
			var line = f.get_line().strip_edges()
			if line == "" or line.begins_with("#") or line.find("=") < 0:
				continue
			var i = line.find("=")
			env[line.substr(0, i).strip_edges()] = line.substr(i + 1).strip_edges()
	_get = func(k): return env.get(k, OS.get_environment(k))


var _get = Callable()


func has_key() -> bool:
	load_env()
	return str(_get.call("THESYS_API_KEY")) != "" \
		or str(_get.call("NEBIUS_API_KEY")) != "" \
		or str(_get.call("OPENAI_API_KEY")) != "" \
		or str(_get.call("OLLAMA_URL")) != ""


func configured_endpoint() -> Dictionary:
	load_env()
	if str(_get.call("THESYS_API_KEY")) != "":
		var m = str(_get.call("OPENUI_MODEL"))
		return {"url": "https://api.thesys.dev/v1/chat/completions",
			"key": str(_get.call("THESYS_API_KEY")),
			"model": m if m != "" else "openai/gpt-4o-mini"}
	if str(_get.call("NEBIUS_API_KEY")) != "":
		return {"url": "https://api.tokenfactory.nebius.com/v1/chat/completions",
			"key": str(_get.call("NEBIUS_API_KEY")), "model": "openai/gpt-oss-120b"}
	if str(_get.call("OPENAI_API_KEY")) != "":
		return {"url": "https://api.openai.com/v1/chat/completions",
			"key": str(_get.call("OPENAI_API_KEY")), "model": "gpt-4o-mini"}
	var ollama = str(_get.call("OLLAMA_URL"))
	if ollama != "":
		return {"url": ollama.rstrip("/") + "/v1/chat/completions",
			"key": "", "model": str(_get.call("OLLAMA_MODEL")) if str(_get.call("OLLAMA_MODEL")) != "" else "llama3.1"}
	return {}


## Start a streaming chat completion. `messages` = [{role, content}].
func start_stream(messages: Array, endpoint = {}, sys = "") -> bool:
	var ep = endpoint if not endpoint.is_empty() else configured_endpoint()
	if ep.is_empty():
		stream_error.emit("no API key configured")
		return false
	url = ep["url"]
	api_key = ep["key"]
	model = ep["model"]
	system_prompt = sys
	# Parse scheme://host[:port]/path (explicit ports needed for local Ollama).
	var rest = url.substr(url.find("://") + 3)
	var slash = rest.find("/")
	var hostport = rest.substr(0, slash) if slash >= 0 else rest
	_pending_path = rest.substr(slash) if slash >= 0 else "/"
	var host = hostport
	var port = -1
	var ci = hostport.rfind(":")
	if ci >= 0:
		host = hostport.substr(0, ci)
		port = int(hostport.substr(ci + 1))
	var tls = url.begins_with("https://")
	http = HTTPClient.new()
	var err = http.connect_to_host(host, port, TLSOptions.client() if tls else null)
	if err != OK:
		stream_error.emit("connect failed: " + error_string(err))
		return false
	_connected = false
	_streaming = true
	_buf = ""
	_sse_buf = ""
	_pending_messages = messages
	set_process(true)
	return true


var _pending_path = ""
var _pending_messages: Array = []


func _process(_delta: float) -> void:
	http.poll()
	match http.get_status():
		HTTPClient.STATUS_RESOLVING, HTTPClient.STATUS_CONNECTING:
			return
		HTTPClient.STATUS_CONNECTED:
			if not _connected:
				_connected = true
				_send_request()
			elif _streaming:
				_read_response()
		HTTPClient.STATUS_REQUESTING:
			return
		HTTPClient.STATUS_BODY:
			_read_body()
		HTTPClient.STATUS_CONNECTION_ERROR, HTTPClient.STATUS_DISCONNECTED, HTTPClient.STATUS_CANT_CONNECT, HTTPClient.STATUS_CANT_RESOLVE:
			stream_error.emit("connection error (status %d)" % http.get_status())
			_finish(false)


func _send_request() -> void:
	var msgs: Array = []
	if system_prompt != "":
		msgs.append({"role": "system", "content": system_prompt})
	msgs.append_array(_pending_messages)
	var body = JSON.stringify({"model": model, "messages": msgs, "stream": true})
	var headers = PackedStringArray([
		"Content-Type: application/json",
		"Accept: text/event-stream",
		"User-Agent: openui-godot/1.0",
	])
	if api_key != "":
		headers.append("Authorization: Bearer " + api_key)
	var err = http.request(HTTPClient.METHOD_POST, _pending_path, headers, body)
	if err != OK:
		stream_error.emit("request failed: " + error_string(err))
		_finish(false)


func _read_response() -> void:
	if http.has_response():
		_streaming = false
		if http.get_response_code() >= 400:
			stream_error.emit("HTTP %d" % http.get_response_code())
			_finish(false)


func _read_body() -> void:
	if http.get_response_code() >= 400:
		stream_error.emit("HTTP %d" % http.get_response_code())
		_finish(false)
		return
	var chunk = http.read_response_body_chunk()
	if chunk.size() > 0:
		_sse_buf += chunk.get_string_from_utf8()
		_parse_sse()


func _parse_sse() -> void:
	while true:
		var idx = _sse_buf.find("\n")
		if idx < 0:
			return
		var line = _sse_buf.substr(0, idx).strip_edges()
		_sse_buf = _sse_buf.substr(idx + 1)
		if line == "":
			continue
		if line.begins_with("data:"):
			var payload = line.substr(5).strip_edges()
			if payload == "[DONE]":
				_finish(true)
				return
			var data = JSON.parse_string(payload)
			if typeof(data) == TYPE_DICTIONARY:
				var choices: Array = data.get("choices", [])
				if choices.size() > 0:
					var delta: String = str(choices[0].get("delta", {}).get("content", ""))
					if delta != "":
						chunk_received.emit(delta)


func _finish(ok: bool) -> void:
	set_process(false)
	_streaming = false
	http.close()
	stream_finished.emit(ok)
