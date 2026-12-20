"""Lets the suites' loopback proxies read both RPC protocols. The app speaks the classic one to
Transmission 3.x/4.0 and JSON-RPC 2.0 (snake_case) to 4.1+; the assertions are written once,
against the classic names."""


def is_jsonrpc(request):
    return "jsonrpc" in request


def camel(key):
    """`tracker_list` → `trackerList`."""
    first, *rest = key.split("_")
    return first + "".join(part[:1].upper() + part[1:] for part in rest)


def classic(request):
    """The request as `{"method", "arguments"}` with a kebab-case method and camelCase argument
    and field names; a classic request is returned unchanged."""
    if not is_jsonrpc(request):
        return request
    arguments = {camel(k): v for k, v in request.get("params", {}).items()}
    if "fields" in arguments:
        arguments["fields"] = [camel(f) for f in arguments["fields"]]
    return {"method": request["method"].replace("_", "-"), "arguments": arguments}


def failure(request, message):
    """A daemon error response in the protocol of `request`."""
    if is_jsonrpc(request):
        return {"jsonrpc": "2.0", "id": request.get("id"),
                "error": {"code": -32603, "message": "Internal error", "data": {"error_string": message}}}
    return {"result": message, "arguments": {}}
