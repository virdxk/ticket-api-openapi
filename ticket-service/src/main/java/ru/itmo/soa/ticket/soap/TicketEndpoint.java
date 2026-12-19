package ru.itmo.soa.ticket.soap;

import lombok.RequiredArgsConstructor;
import org.springframework.ws.server.endpoint.annotation.Endpoint;
import org.springframework.ws.server.endpoint.annotation.PayloadRoot;
import org.springframework.ws.server.endpoint.annotation.RequestPayload;
import org.springframework.ws.server.endpoint.annotation.ResponsePayload;
import ru.itmo.soa.ticket.service.TicketService;
import ru.itmo.soa.ticket.soap.model.*;
import ru.itmo.soa.soap.SoapTransport;

import static ru.itmo.soa.ticket.utils.Constants.SOAP_NAMESPACE;
import static ru.itmo.soa.ticket.soap.TicketSoapMapper.*;

@Endpoint
@RequiredArgsConstructor
public class TicketEndpoint {
    private final TicketService service;
    private final SoapTransport soap;

    @PayloadRoot(namespace = SOAP_NAMESPACE, localPart = "CreateRequest")
    @ResponsePayload
    public CreateResponse create(@RequestPayload CreateRequest request) {
        var create = toCreate(request.getBody());
        var response = new CreateResponse();
        response.setData(toResource(service.create(soap.validate(create))));
        return response;
    }

    @PayloadRoot(namespace = SOAP_NAMESPACE, localPart = "ListRequest")
    @ResponsePayload
    public ListResponse list(@RequestPayload ListRequest request) {
        var result = service.list(SoapTransport.page(request.getPage()), SoapTransport.size(request.getSize()),
                request.getSort(), request.getFilter());
        var page = new Page();
        page.setItems(new PageItems());
        result.getItems().forEach(item -> page.getItems().getItem().add(toResource(item)));
        page.setPage(result.getPage());
        page.setSize(result.getSize());
        page.setTotalElements(result.getTotalElements());
        page.setTotalPages(result.getTotalPages());
        var response = new ListResponse();
        response.setData(page);
        return response;
    }

    @PayloadRoot(namespace = SOAP_NAMESPACE, localPart = "GetRequest")
    @ResponsePayload
    public GetResponse get(@RequestPayload GetRequest request) {
        var response = new GetResponse();
        response.setData(toResource(service.get(SoapTransport.id(request.getTicketId(), "ticketId"))));
        return response;
    }

    @PayloadRoot(namespace = SOAP_NAMESPACE, localPart = "UpdateRequest")
    @ResponsePayload
    public UpdateResponse update(@RequestPayload UpdateRequest request) {
        long id = SoapTransport.id(request.getTicketId(), "ticketId");
        var patch = toPatch(request.getBody());
        var response = new UpdateResponse();
        response.setData(toResource(service.update(id, soap.validate(patch))));
        return response;
    }

    @PayloadRoot(namespace = SOAP_NAMESPACE, localPart = "DeleteRequest")
    @ResponsePayload
    public DeleteResponse delete(@RequestPayload DeleteRequest request) {
        service.delete(SoapTransport.id(request.getTicketId(), "ticketId"));
        return new DeleteResponse();
    }

    @PayloadRoot(namespace = SOAP_NAMESPACE, localPart = "DeleteByTypeRequest")
    @ResponsePayload
    public DeleteByTypeResponse deleteByType(@RequestPayload DeleteByTypeRequest request) {
        service.deleteAnyByType(toTicketType(request.getType()));
        return new DeleteByTypeResponse();
    }
}
