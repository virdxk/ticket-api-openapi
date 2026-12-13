package ru.itmo.soa.person.soap;

import org.springframework.ws.server.endpoint.annotation.Endpoint;
import org.springframework.ws.server.endpoint.annotation.PayloadRoot;
import org.springframework.ws.server.endpoint.annotation.RequestPayload;
import org.springframework.ws.server.endpoint.annotation.ResponsePayload;
import org.w3c.dom.Element;
import ru.itmo.soa.person.api.model.PersonCreate;
import ru.itmo.soa.person.api.model.PersonPatch;
import ru.itmo.soa.person.service.PersonService;
import ru.itmo.soa.soap.SoapTransport;

@Endpoint
public class PersonEndpoint {
    static final String NAMESPACE = "urn:soa:lab4:person";

    private final PersonService service;
    private final SoapTransport soap;

    public PersonEndpoint(PersonService service, SoapTransport soap) {
        this.service = service;
        this.soap = soap;
    }

    @PayloadRoot(namespace = NAMESPACE, localPart = "CreateRequest")
    @ResponsePayload
    public Element create(@RequestPayload Element request) {
        return soap.reply(request, service.create(soap.body(request, PersonCreate.class)));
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
        return soap.reply(request, service.get(SoapTransport.id(request, "personId")));
    }

    @PayloadRoot(namespace = NAMESPACE, localPart = "UpdateRequest")
    @ResponsePayload
    public Element update(@RequestPayload Element request) {
        return soap.reply(request, service.update(SoapTransport.id(request, "personId"),
                soap.body(request, PersonPatch.class)));
    }

    @PayloadRoot(namespace = NAMESPACE, localPart = "DeleteRequest")
    @ResponsePayload
    public Element delete(@RequestPayload Element request) {
        service.delete(SoapTransport.id(request, "personId"));
        return soap.reply(request, null);
    }
}
