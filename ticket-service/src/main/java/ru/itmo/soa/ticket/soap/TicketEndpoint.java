package ru.itmo.soa.ticket.soap;

import lombok.RequiredArgsConstructor;
import org.springframework.ws.server.endpoint.annotation.Endpoint;
import org.springframework.ws.server.endpoint.annotation.PayloadRoot;
import org.springframework.ws.server.endpoint.annotation.RequestPayload;
import org.springframework.ws.server.endpoint.annotation.ResponsePayload;
import ru.itmo.soa.ticket.service.TicketService;
import ru.itmo.soa.ticket.soap.model.*;

import static java.util.Objects.requireNonNullElse;
import static ru.itmo.soa.ticket.soap.TicketSoapMapper.*;
import static ru.itmo.soa.ticket.utils.Constants.SOAP_NAMESPACE;
import static ru.itmo.soa.soap.utils.Constants.DEFAULT_PAGE;
import static ru.itmo.soa.soap.utils.Constants.DEFAULT_SIZE;

@Endpoint
@RequiredArgsConstructor
public class TicketEndpoint {
    private final TicketService service;

    @PayloadRoot(namespace = SOAP_NAMESPACE, localPart = "CreateRequest")
    @ResponsePayload
    public CreateResponse create(@RequestPayload CreateRequest request) {
        var response = new CreateResponse();
        response.setData(toResource(service.create(toCreate(request.getBody()))));
        return response;
    }

    @PayloadRoot(namespace = SOAP_NAMESPACE, localPart = "ListRequest")
    @ResponsePayload
    public ListResponse list(@RequestPayload ListRequest request) {
        var page = service.list(requireNonNullElse(request.getPage(), DEFAULT_PAGE),
                requireNonNullElse(request.getSize(), DEFAULT_SIZE), request.getSort(), request.getFilter());
        var response = new ListResponse();
        response.setData(toPage(page));
        return response;
    }

    @PayloadRoot(namespace = SOAP_NAMESPACE, localPart = "GetRequest")
    @ResponsePayload
    public GetResponse get(@RequestPayload GetRequest request) {
        var response = new GetResponse();
        response.setData(toResource(service.get(request.getTicketId())));
        return response;
    }

    @PayloadRoot(namespace = SOAP_NAMESPACE, localPart = "UpdateRequest")
    @ResponsePayload
    public UpdateResponse update(@RequestPayload UpdateRequest request) {
        var patch = toPatch(request.getBody());
        var response = new UpdateResponse();
        response.setData(toResource(service.update(request.getTicketId(), patch)));
        return response;
    }

    @PayloadRoot(namespace = SOAP_NAMESPACE, localPart = "DeleteRequest")
    @ResponsePayload
    public DeleteResponse delete(@RequestPayload DeleteRequest request) {
        service.delete(request.getTicketId());
        return new DeleteResponse();
    }

    @PayloadRoot(namespace = SOAP_NAMESPACE, localPart = "DeleteByTypeRequest")
    @ResponsePayload
    public DeleteByTypeResponse deleteByType(@RequestPayload DeleteByTypeRequest request) {
        service.deleteAnyByType(toTicketType(request.getType()));
        return new DeleteByTypeResponse();
    }
}
