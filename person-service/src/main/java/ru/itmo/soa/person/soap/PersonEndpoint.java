package ru.itmo.soa.person.soap;

import lombok.RequiredArgsConstructor;
import org.springframework.ws.server.endpoint.annotation.Endpoint;
import org.springframework.ws.server.endpoint.annotation.PayloadRoot;
import org.springframework.ws.server.endpoint.annotation.RequestPayload;
import org.springframework.ws.server.endpoint.annotation.ResponsePayload;
import org.w3c.dom.Element;
import ru.itmo.soa.person.api.model.PersonCreate;
import ru.itmo.soa.person.api.model.PersonPatch;
import ru.itmo.soa.person.service.PersonService;
import ru.itmo.soa.soap.SoapTransport;

import static ru.itmo.soa.person.utils.Constants.SOAP_NAMESPACE;

@Endpoint
@RequiredArgsConstructor
public class PersonEndpoint {
    private final PersonService service;
    private final SoapTransport soap;

    @PayloadRoot(namespace = SOAP_NAMESPACE, localPart = "CreateRequest")
    @ResponsePayload
    public Element create(@RequestPayload Element request) {
        return soap.reply(request, service.create(soap.body(request, PersonCreate.class)));
    }

    @PayloadRoot(namespace = SOAP_NAMESPACE, localPart = "ListRequest")
    @ResponsePayload
    public Element list(@RequestPayload Element request) {
        return soap.reply(request, service.list(SoapTransport.page(request), SoapTransport.size(request),
                SoapTransport.values(request, "sort"), SoapTransport.values(request, "filter")));
    }

    @PayloadRoot(namespace = SOAP_NAMESPACE, localPart = "GetRequest")
    @ResponsePayload
    public Element get(@RequestPayload Element request) {
        return soap.reply(request, service.get(SoapTransport.id(request, "personId")));
    }

    @PayloadRoot(namespace = SOAP_NAMESPACE, localPart = "UpdateRequest")
    @ResponsePayload
    public Element update(@RequestPayload Element request) {
        return soap.reply(request, service.update(SoapTransport.id(request, "personId"),
                soap.body(request, PersonPatch.class)));
    }

    @PayloadRoot(namespace = SOAP_NAMESPACE, localPart = "DeleteRequest")
    @ResponsePayload
    public Element delete(@RequestPayload Element request) {
        service.delete(SoapTransport.id(request, "personId"));
        return soap.reply(request, null);
    }
}
