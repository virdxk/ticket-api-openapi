package ru.itmo.soa.person.soap;

import lombok.RequiredArgsConstructor;
import org.springframework.ws.server.endpoint.annotation.Endpoint;
import org.springframework.ws.server.endpoint.annotation.PayloadRoot;
import org.springframework.ws.server.endpoint.annotation.RequestPayload;
import org.springframework.ws.server.endpoint.annotation.ResponsePayload;
import ru.itmo.soa.person.api.model.Person;
import ru.itmo.soa.person.api.model.PersonCreate;
import ru.itmo.soa.person.api.model.PersonPatch;
import ru.itmo.soa.person.service.PersonService;
import ru.itmo.soa.person.soap.model.*;
import ru.itmo.soa.soap.SoapTransport;

import javax.xml.datatype.DatatypeFactory;
import javax.xml.datatype.XMLGregorianCalendar;
import java.time.LocalDate;

import static ru.itmo.soa.person.utils.Constants.SOAP_NAMESPACE;

@Endpoint
@RequiredArgsConstructor
public class PersonEndpoint {
    private final PersonService service;
    private final SoapTransport soap;

    @PayloadRoot(namespace = SOAP_NAMESPACE, localPart = "CreateRequest")
    @ResponsePayload
    public CreateResponse create(@RequestPayload CreateRequest request) {
        var body = request.getBody();
        var create = new PersonCreate(body.getFirstName(), body.getLastName(), birthday(body.getBirthday()));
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
        response.setData(toResource(service.get(SoapTransport.id(request.getPersonId(), "personId"))));
        return response;
    }

    @PayloadRoot(namespace = SOAP_NAMESPACE, localPart = "UpdateRequest")
    @ResponsePayload
    public UpdateResponse update(@RequestPayload UpdateRequest request) {
        long id = SoapTransport.id(request.getPersonId(), "personId");
        var body = request.getBody();
        var patch = new PersonPatch().firstName(body.getFirstName()).lastName(body.getLastName())
                .birthday(birthday(body.getBirthday()));
        var response = new UpdateResponse();
        response.setData(toResource(service.update(id, soap.validate(patch))));
        return response;
    }

    @PayloadRoot(namespace = SOAP_NAMESPACE, localPart = "DeleteRequest")
    @ResponsePayload
    public DeleteResponse delete(@RequestPayload DeleteRequest request) {
        service.delete(SoapTransport.id(request.getPersonId(), "personId"));
        return new DeleteResponse();
    }

    private static LocalDate birthday(XMLGregorianCalendar date) {
        return date == null ? null : LocalDate.of(date.getYear(), date.getMonth(), date.getDay());
    }

    private static Resource toResource(Person person) {
        var resource = new Resource();
        resource.setId(person.getId());
        resource.setFirstName(person.getFirstName());
        resource.setLastName(person.getLastName());
        resource.setBirthday(DatatypeFactory.newDefaultInstance().newXMLGregorianCalendar(person.getBirthday().toString()));
        return resource;
    }
}
