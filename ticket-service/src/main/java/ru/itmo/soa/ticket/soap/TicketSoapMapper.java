package ru.itmo.soa.ticket.soap;

import jakarta.xml.bind.JAXBElement;
import ru.itmo.soa.soap.SoapTransport;
import ru.itmo.soa.ticket.api.model.Coordinates;
import ru.itmo.soa.ticket.api.model.Ticket;
import ru.itmo.soa.ticket.api.model.TicketCreate;
import ru.itmo.soa.ticket.api.model.TicketPatch;
import ru.itmo.soa.ticket.api.model.TicketType;
import ru.itmo.soa.ticket.api.model.VenueInput;
import ru.itmo.soa.ticket.api.model.VenueType;
import ru.itmo.soa.ticket.soap.model.CreateBody;
import ru.itmo.soa.ticket.soap.model.ObjectFactory;
import ru.itmo.soa.ticket.soap.model.Resource;
import ru.itmo.soa.ticket.soap.model.UpdateBody;
import ru.itmo.soa.ticket.soap.model.Venue;

final class TicketSoapMapper {
    static TicketCreate toCreate(CreateBody body) {
        return new TicketCreate(body.getName(), coordinates(body.getCoordinates()), body.getComment())
                .price(value(body.getPrice()))
                .type(toTicketType(value(body.getType())))
                .venue(venue(value(body.getVenue())));
    }

    static TicketPatch toPatch(UpdateBody body) {
        var patch = new TicketPatch().name(body.getName()).comment(body.getComment());
        if (body.getCoordinates() != null) patch.coordinates(coordinates(body.getCoordinates()));
        if (body.getPrice() != null) patch.price(body.getPrice().getValue());
        if (body.getType() != null) patch.type(toTicketType(body.getType().getValue()));
        if (body.getVenue() != null) patch.venue(venue(body.getVenue().getValue()));
        return patch;
    }

    private static <T> T value(JAXBElement<T> element) {
        return element == null ? null : element.getValue();
    }

    private static Coordinates coordinates(ru.itmo.soa.ticket.soap.model.Coordinates source) {
        return new Coordinates(source.getX(), source.getY());
    }

    static TicketType toTicketType(ru.itmo.soa.ticket.soap.model.TicketType type) {
        return type == null ? null : TicketType.fromValue(type.value());
    }

    private static VenueInput venue(ru.itmo.soa.ticket.soap.model.VenueInput source) {
        return source == null ? null : new VenueInput(source.getName(), source.getCapacity(),
                VenueType.fromValue(source.getType().value()));
    }

    static Resource toResource(Ticket ticket) {
        var factory = new ObjectFactory();
        var resource = new Resource();
        resource.setId(ticket.getId());
        resource.setName(ticket.getName());
        var coordinates = factory.createCoordinates();
        coordinates.setX(ticket.getCoordinates().getX());
        coordinates.setY(ticket.getCoordinates().getY());
        resource.setCoordinates(coordinates);
        resource.setCreationDate(SoapTransport.dateTime(ticket.getCreationDate()));
        resource.setComment(ticket.getComment());
        resource.setPrice(factory.createResourcePrice(ticket.getPrice().orElse(null)));
        var type = ticket.getType().orElse(null);
        resource.setType(factory.createResourceType(type == null ? null
                : ru.itmo.soa.ticket.soap.model.TicketType.fromValue(type.getValue())));
        resource.setVenue(factory.createResourceVenue(toVenue(ticket.getVenue().orElse(null))));
        return resource;
    }

    private static Venue toVenue(ru.itmo.soa.ticket.api.model.Venue source) {
        if (source == null) return null;
        var venue = new Venue();
        venue.setId(source.getId());
        venue.setName(source.getName());
        venue.setCapacity(source.getCapacity());
        venue.setType(ru.itmo.soa.ticket.soap.model.VenueType.fromValue(source.getType().getValue()));
        return venue;
    }
}
