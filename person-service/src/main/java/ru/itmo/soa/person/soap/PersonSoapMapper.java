package ru.itmo.soa.person.soap;

import ru.itmo.soa.person.api.model.Person;
import ru.itmo.soa.person.api.model.PersonCreate;
import ru.itmo.soa.person.api.model.PersonPage;
import ru.itmo.soa.person.api.model.PersonPatch;
import ru.itmo.soa.person.soap.model.*;

final class PersonSoapMapper {
    static PersonCreate toCreate(CreateBody body) {
        if (body == null) return null;
        return new PersonCreate(body.getFirstName(), body.getLastName(), body.getBirthday());
    }

    static PersonPatch toPatch(UpdateBody body) {
        if (body == null) return null;
        return new PersonPatch().firstName(body.getFirstName()).lastName(body.getLastName())
                .birthday(body.getBirthday());
    }

    static Resource toResource(Person person) {
        var resource = new Resource();
        resource.setId(person.getId());
        resource.setFirstName(person.getFirstName());
        resource.setLastName(person.getLastName());
        resource.setBirthday(person.getBirthday());
        return resource;
    }

    static Page toPage(PersonPage source) {
        var page = new Page();
        page.setItems(new PageItems());
        source.getItems().forEach(item -> page.getItems().getItem().add(toResource(item)));
        page.setPage(source.getPage());
        page.setSize(source.getSize());
        page.setTotalElements(source.getTotalElements());
        page.setTotalPages(source.getTotalPages());
        return page;
    }
}
