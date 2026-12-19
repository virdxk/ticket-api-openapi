package ru.itmo.soa.soap;

import jakarta.annotation.PostConstruct;
import jakarta.validation.Validator;
import jakarta.xml.bind.JAXB;
import lombok.RequiredArgsConstructor;
import org.springframework.context.MessageSource;
import org.springframework.context.i18n.LocaleContextHolder;
import org.springframework.http.ResponseEntity;
import org.springframework.stereotype.Component;
import org.springframework.ws.context.MessageContext;
import org.springframework.ws.server.endpoint.AbstractEndpointExceptionResolver;
import org.springframework.ws.soap.SoapMessage;
import ru.itmo.soa.common.error.ApiError;
import ru.itmo.soa.common.error.ApiException;
import ru.itmo.soa.common.error.ApiExceptionHandler;
import ru.itmo.soa.soap.fault.Detail;
import ru.itmo.soa.soap.fault.Error;
import ru.itmo.soa.soap.fault.ErrorData;

import javax.xml.datatype.DatatypeFactory;
import javax.xml.datatype.XMLGregorianCalendar;
import java.time.OffsetDateTime;
import java.time.format.DateTimeFormatter;
import java.util.List;

import static ru.itmo.soa.common.utils.Constants.ERROR_BODY_INVALID;
import static ru.itmo.soa.common.utils.Constants.ERROR_PARAM_CONSTRAINTS;
import static ru.itmo.soa.soap.utils.Constants.RUSSIAN;

@Component
@RequiredArgsConstructor
public class SoapTransport extends AbstractEndpointExceptionResolver {
    private final Validator validator;
    private final MessageSource messages;
    private final ApiExceptionHandler errors;

    @PostConstruct
    private void init() {
        setOrder(0);
    }

    public <T> T validate(T value) {
        var violations = validator.validate(value);
        if (!violations.isEmpty()) {
            var violation = violations.iterator().next();
            throw new InvalidBody(ApiError.of(messages.getMessage(ERROR_BODY_INVALID, null, RUSSIAN),
                    List.of(new ApiError.Detail(violation.getPropertyPath().toString(), violation.getMessage()))));
        }
        return value;
    }

    public static long id(long value, String name) {
        if (value < 1) {
            throw ApiException.badRequest(ERROR_PARAM_CONSTRAINTS, name, "1–" + Long.MAX_VALUE);
        }
        return value;
    }

    public static int page(Integer value) {
        if (value != null && value < 1) {
            throw ApiException.badRequest(ERROR_PARAM_CONSTRAINTS, "page", "1–" + Integer.MAX_VALUE);
        }
        return value == null ? 1 : value;
    }

    public static int size(Integer value) {
        if (value != null && (value < 1 || value > 100)) {
            throw ApiException.badRequest(ERROR_PARAM_CONSTRAINTS, "size", "1–100");
        }
        return value == null ? 20 : value;
    }

    public static XMLGregorianCalendar dateTime(OffsetDateTime value) {
        return DatatypeFactory.newDefaultInstance()
                .newXMLGregorianCalendar(value.format(DateTimeFormatter.ISO_OFFSET_DATE_TIME));
    }

    @Override
    protected boolean resolveExceptionInternal(MessageContext context, Object endpoint, Exception exception) {
        var previous = LocaleContextHolder.getLocaleContext();
        LocaleContextHolder.setLocale(RUSSIAN);
        try {
            ResponseEntity<ApiError> response = exception instanceof InvalidBody invalid
                    ? ResponseEntity.unprocessableEntity().body(invalid.error)
                    : exception instanceof ApiException api ? errors.handleApi(api) : errors.handleOther(exception);
            var body = ((SoapMessage) context.getResponse()).getSoapBody();
            ApiError error = response.getBody();
            var fault = response.getStatusCode().is4xxClientError()
                    ? body.addClientOrSenderFault(error.message(), RUSSIAN)
                    : body.addServerOrReceiverFault(error.message(), RUSSIAN);
            var detail = new Error();
            detail.setStatus(response.getStatusCode().value());
            detail.setData(errorData(error));
            JAXB.marshal(detail, fault.addFaultDetail().getResult());
            return true;
        } finally {
            LocaleContextHolder.setLocaleContext(previous);
        }
    }

    private static ErrorData errorData(ApiError error) {
        var data = new ErrorData();
        data.setMessage(error.message());
        data.setTime(dateTime(error.time()));
        data.setDetails(new ErrorData.Details());
        for (var item : error.details()) {
            var detail = new Detail();
            detail.setField(item.field());
            detail.setMessage(item.message());
            data.getDetails().getItem().add(detail);
        }
        return data;
    }

    @RequiredArgsConstructor
    private static final class InvalidBody extends RuntimeException {
        private final ApiError error;
    }
}
