package ru.itmo.soa.ticket.soap;

import jakarta.xml.bind.JAXBElement;
import ru.itmo.soa.common.error.ApiException;
import ru.itmo.soa.ticket.api.model.Coordinates;
import ru.itmo.soa.ticket.api.model.Ticket;
import ru.itmo.soa.ticket.api.model.TicketCreate;
import ru.itmo.soa.ticket.api.model.TicketPage;
import ru.itmo.soa.ticket.api.model.TicketPatch;
import ru.itmo.soa.ticket.api.model.TicketType;
import ru.itmo.soa.ticket.api.model.VenueInput;
import ru.itmo.soa.ticket.api.model.VenueType;
import ru.itmo.soa.ticket.soap.model.CreateBody;
import ru.itmo.soa.ticket.soap.model.ObjectFactory;
import ru.itmo.soa.ticket.soap.model.Page;
import ru.itmo.soa.ticket.soap.model.PageItems;
import ru.itmo.soa.ticket.soap.model.Resource;
import ru.itmo.soa.ticket.soap.model.UpdateBody;
import ru.itmo.soa.ticket.soap.model.Venue;

import java.util.function.Function;

import static ru.itmo.soa.common.utils.Constants.ERROR_FIELD_UNKNOWN;

final class TicketSoapMapper {
    static TicketCreate toCreate(CreateBody body) {
        if (body == null) return null;
        return new TicketCreate(body.getName(), coordinates(body.getCoordinates()), body.getComment())
                .price(value(body.getPrice(), Float::valueOf))
                .type(value(body.getType(), TicketType::fromValue))
                .venue(value(body.getVenue(), TicketSoapMapper::venue));
    }

    static TicketPatch toPatch(UpdateBody body) {
        if (body == null) return null;
        var patch = new TicketPatch().name(body.getName()).comment(body.getComment());
        if (body.getCoordinates() != null) patch.coordinates(coordinates(body.getCoordinates()));
        if (body.getPrice() != null) patch.price(value(body.getPrice(), Float::valueOf));
        if (body.getType() != null) patch.type(value(body.getType(), TicketType::fromValue));
        if (body.getVenue() != null) patch.venue(value(body.getVenue(), TicketSoapMapper::venue));
        return patch;
    }

    private static <S, T> T value(JAXBElement<S> element, Function<S, T> convert) {
        if (element == null || element.isNil()) return null;
        try {
            return convert.apply(element.getValue());
        } catch (IllegalArgumentException ex) {
            throw ApiException.badRequest(ERROR_FIELD_UNKNOWN);
        }
    }

    private static Coordinates coordinates(ru.itmo.soa.ticket.soap.model.Coordinates source) {
        return source == null ? null : new Coordinates(source.getX(), source.getY());
    }

    static TicketType toTicketType(ru.itmo.soa.ticket.soap.model.TicketType type) {
        if (type == null) throw ApiException.badRequest(ERROR_FIELD_UNKNOWN);
        return TicketType.fromValue(type.value());
    }

    private static VenueInput venue(ru.itmo.soa.ticket.soap.model.VenueInput source) {
        return new VenueInput(source.getName(), source.getCapacity(),
                source.getType() == null ? null : VenueType.fromValue(source.getType().value()));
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
        resource.setCreationDate(ticket.getCreationDate());
        resource.setComment(ticket.getComment());
        resource.setPrice(factory.createResourcePrice(ticket.getPrice().orElse(null)));
        var type = ticket.getType().orElse(null);
        resource.setType(factory.createResourceType(type == null ? null
                : ru.itmo.soa.ticket.soap.model.TicketType.fromValue(type.getValue())));
        resource.setVenue(factory.createResourceVenue(toVenue(ticket.getVenue().orElse(null))));
        return resource;
    }

    static Page toPage(TicketPage source) {
        var page = new Page();
        page.setItems(new PageItems());
        source.getItems().forEach(item -> page.getItems().getItem().add(toResource(item)));
        page.setPage(source.getPage());
        page.setSize(source.getSize());
        page.setTotalElements(source.getTotalElements());
        page.setTotalPages(source.getTotalPages());
        return page;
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
