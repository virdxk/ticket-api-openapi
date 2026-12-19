%dw 2.0
import try from dw::Runtime
import every from dw::core::Arrays
ns soap http://schemas.xmlsoap.org/soap/envelope/

fun canWriteBody(body: Object): Boolean =
    entriesOf(body) every ((field) ->
        ((field.key as String) matches /^[a-zA-Z][a-zA-Z0-9]*$/)
        and !(field.value is Array)
        and (!(field.value is Object) or canWriteBody(field.value)))

fun route(request: Any, payload: Any) = do {
    var parts = request.requestPath splitBy "/"
    var service = parts[1] default ""
    var resource = parts[2] default ""
    var ticket = service == "ticket-service" and resource == "tickets"
    var person = service == "person-service" and resource == "persons"
    var method = request.method
    var id = parts[3] default ""
    var count = sizeOf(parts)
    var operations = if (count == 3) { GET: "List", POST: "Create" }
                     else if (count == 4 and id != "") { GET: "Get", PATCH: "Update", DELETE: "Delete" }
                     else if (ticket and count == 6 and id == "actions" and parts[4] == "by-type" and parts[5] != "")
                          { DELETE: "DeleteByType" }
                     else {}
    var operation = if (ticket or person) operations[method] else null
    var needsBody = operation == "Create" or operation == "Update"
    var body = if (needsBody) try(() -> read(payload, "application/json")).result else null
    ---
    {
        service: if (ticket) "ticket" else "person",
        operation: if (needsBody and (!(body is Object) or !canWriteBody(body))) null else operation,
        body: body,
        status: if ((ticket or person) and !isEmpty(operations)) 400 else 404,
        id: id,
        ticketType: parts[5] default ""
    }
}

fun soapRequest(route: Any, request: Any) = do {
    var operation = route.operation
    var serviceNamespace = {uri: "urn:soa:lab4:" ++ route.service, prefix: "svc"} as Namespace
    var query = request.queryParams
    fun call(svc: Namespace) =
        if (operation == "List") {
            svc#ListRequest: {
                (svc#page: query.page) if (query.page != null),
                (svc#size: query.size) if (query.size != null),
                ((query.*sort default []) map ((value) -> {svc#sort: value})),
                ((query.*filter default []) map ((value) -> {svc#filter: value}))
            }
        } else if (operation == "DeleteByType") {
            svc#DeleteByTypeRequest: {svc#'type': route.ticketType}
        } else do {
            var id = if (route.service == "ticket") {svc#ticketId: route.id}
                     else {svc#personId: route.id}
            var body = {svc#body @(xmlns: svc.uri): route.body}
            ---
            if (operation == "Create") {svc#CreateRequest: body}
            else if (operation == "Update") {svc#UpdateRequest: id ++ body}
            else if (operation == "Delete") {svc#DeleteRequest: id}
            else {svc#GetRequest: id}
        }
    ---
    {soap#Envelope: {soap#Body: call(serviceNamespace)}}
}

var numeric = ["id", "x", "y", "price", "capacity", "page", "size", "totalElements", "totalPages"]
fun decode(node: Any) =
    if (node is Object)
        node mapObject ((value, key) -> {
            (key as String):
                if (["items", "details"] contains (key as String))
                    if (value is Object) (value.*item default []) map ((item) -> decode(item)) else []
                else if (value != null and (numeric contains (key as String))) value as Number
                else decode(value)
        })
    else node

fun restResponse(route: Any, request: Any, payload: Any) = do {
    var message = read(payload as String, "application/xml", {nullValueOn: "none"})
    var body = message.soap#Envelope.soap#Body
    var fault = body.soap#Fault
    var data = if (body[0] is Object) body[0].data else null
    ---
    if (fault != null)
        {status: fault.detail.error.status as Number, body: decode(fault.detail.error.data)}
    else if (route.operation == "Delete" or route.operation == "DeleteByType")
        {status: 204}
    else if (route.operation == "Create")
        {status: 201, body: decode(data), headers: {
            Location: "https://127.0.0.1:41393" ++ request.requestPath ++ "/" ++ (data.id as String)
        }}
    else
        {status: 200, body: decode(data)}
}
