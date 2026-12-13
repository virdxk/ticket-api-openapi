package ru.itmo.soa.ticket.soap;

import org.springframework.ws.server.endpoint.annotation.Endpoint;
import org.springframework.ws.server.endpoint.annotation.PayloadRoot;
import org.springframework.ws.server.endpoint.annotation.RequestPayload;
import org.springframework.ws.server.endpoint.annotation.ResponsePayload;
import org.w3c.dom.Element;
import ru.itmo.soa.ticket.api.model.TicketCreate;
import ru.itmo.soa.ticket.api.model.TicketPatch;
import ru.itmo.soa.ticket.api.model.TicketType;
import ru.itmo.soa.common.error.ApiException;
import static ru.itmo.soa.common.utils.Constants.ERROR_PARAM_VALUE;
import ru.itmo.soa.ticket.service.TicketService;
import ru.itmo.soa.soap.SoapTransport;

@Endpoint
public class TicketEndpoint {
    static final String NAMESPACE = "urn:soa:lab4:ticket";

    private final TicketService service;
    private final SoapTransport soap;

    public TicketEndpoint(TicketService service, SoapTransport soap) {
        this.service = service;
        this.soap = soap;
    }

    @PayloadRoot(namespace = NAMESPACE, localPart = "CreateRequest")
    @ResponsePayload
    public Element create(@RequestPayload Element request) {
        return soap.reply(request, service.create(soap.body(request, TicketCreate.class)));
    }

    @PayloadRoot(namespace = NAMESPACE, localPart = "ListRequest")
    @ResponsePayload
    public Element list(@RequestPayload Element request) {
        return soap.reply(request, service.list(SoapTransport.page(request), SoapTransport.size(request),
                SoapTransport.values(request, "sort"), SoapTransport.values(request, "filter")));
    }

    @PayloadRoot(namespace = NAMESPACE, localPart = "GetRequest")
    @ResponsePayload
    public Element get(@RequestPayload Element request) {
        return soap.reply(request, service.get(SoapTransport.id(request, "ticketId")));
    }

    @PayloadRoot(namespace = NAMESPACE, localPart = "UpdateRequest")
    @ResponsePayload
    public Element update(@RequestPayload Element request) {
        return soap.reply(request, service.update(SoapTransport.id(request, "ticketId"),
                soap.body(request, TicketPatch.class)));
    }

    @PayloadRoot(namespace = NAMESPACE, localPart = "DeleteRequest")
    @ResponsePayload
    public Element delete(@RequestPayload Element request) {
        service.delete(SoapTransport.id(request, "ticketId"));
        return soap.reply(request, null);
    }

    @PayloadRoot(namespace = NAMESPACE, localPart = "DeleteByTypeRequest")
    @ResponsePayload
    public Element deleteByType(@RequestPayload Element request) {
        String value = SoapTransport.text(request, "type");
        TicketType type;
        try {
            type = TicketType.fromValue(value);
        } catch (IllegalArgumentException e) {
            throw ApiException.badRequest(ERROR_PARAM_VALUE, "type", value);
        }
        service.deleteAnyByType(type);
        return soap.reply(request, null);
    }
}
