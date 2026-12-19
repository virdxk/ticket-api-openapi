%dw 2.0
import try from dw::Runtime
ns soap http://schemas.xmlsoap.org/soap/envelope/

fun xmlFields(body: Object): Object =
    body mapObject ((value, key) -> {
        ((key): if (value is Object) xmlFields(value) else value)
            if (((key as String) matches /^[a-zA-Z][a-zA-Z0-9]*$/) and !(value is Array))
    })

fun route(request: Any, payload: Any) = do {
    var path = request.requestPath splitBy "/"
    var service = if (path[1 to 2] == ["ticket-service", "tickets"]) "ticket"
                  else if (path[1 to 2] == ["person-service", "persons"]) "person"
                  else null
    var methods = sizeOf(path) match {
        case 3 -> { GET: "List", POST: "Create" }
        case 4 -> { GET: "Get", PATCH: "Update", DELETE: "Delete" }
        case count if (count == 6 and service == "ticket" and path[3 to 4] == ["actions", "by-type"]) ->
            { DELETE: "DeleteByType" }
        else -> {}
    }
    var operation = methods[request.method]
    var needsBody = ["Create", "Update"] contains operation
    var body = if (needsBody) try(() -> read(payload, "application/json")).result else null
    ---
    if (service == null or isEmpty(methods)) {status: 404}
    else if (operation == null or (needsBody and !(body is Object))) {status: 400}
    else {service: service, operation: operation, id: path[3], ticketType: path[5], body: body}
}

fun soapRequest(route: Any, request: Any) = do {
    var query = request.queryParams
    var fields = route.operation match {
        case "List" -> {
            (page: query.page) if (query.page?),
            (size: query.size) if (query.size?),
            (sort: query.*sort) if (query.sort?),
            (filter: query.*filter) if (query.filter?)
        }
        case "DeleteByType" -> {'type': route.ticketType}
        else -> {
            ("$(route.service)Id": route.id) if (route.id != null),
            (body: xmlFields(route.body)) if (route.body != null)
        }
    }
    ---
    {soap#Envelope: {soap#Body: {
        "$(route.operation)Request" @(xmlns: "urn:soa:lab4:$(route.service)"): fields
    }}}
}

var numeric = ["id", "x", "y", "price", "capacity", "page", "size", "totalElements", "totalPages"]

fun decode(node: Object) = node mapObject ((value, key) -> {
    (key): if (["items", "details"] contains (key as String))
               if (value is Object) value.*item map ((item) -> decode(item)) else []
           else if (value is Object) decode(value)
           else if (value != null and (numeric contains (key as String))) value as Number
           else value
})

fun restResponse(route: Any, request: Any, payload: Any) = do {
    var message = read(payload, "application/xml", {nullValueOn: "none"})
    var body = message.soap#Envelope.soap#Body
    var result = body[0]
    ---
    if (body.soap#Fault?)
        {status: result.detail.error.status as Number, body: decode(result.detail.error.data)}
    else if (request.method == "DELETE")
        {status: 204}
    else if (route.operation == "Create")
        {status: 201, body: decode(result.data), headers: {
            Location: "https://127.0.0.1:41393" ++ request.requestPath ++ "/" ++ result.data.id
        }}
    else
        {status: 200, body: decode(result.data)}
}
