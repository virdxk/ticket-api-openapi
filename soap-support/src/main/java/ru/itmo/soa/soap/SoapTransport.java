package ru.itmo.soa.soap;

import jakarta.annotation.PostConstruct;
import jakarta.xml.bind.JAXB;
import lombok.RequiredArgsConstructor;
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

import java.time.OffsetDateTime;
import java.time.format.DateTimeFormatter;

import static ru.itmo.soa.soap.utils.Constants.RUSSIAN;

@Component
@RequiredArgsConstructor
public class SoapTransport extends AbstractEndpointExceptionResolver {
    private final ApiExceptionHandler errors;

    @PostConstruct
    private void init() {
        setOrder(0);
    }

    public static String dateTime(OffsetDateTime value) {
        return value.format(DateTimeFormatter.ISO_OFFSET_DATE_TIME);
    }

    @Override
    protected boolean resolveExceptionInternal(MessageContext context, Object endpoint, Exception exception) {
        var response = errorResponse(exception);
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
    }

    private ResponseEntity<ApiError> errorResponse(Exception exception) {
        var previous = LocaleContextHolder.getLocaleContext();
        LocaleContextHolder.setLocale(RUSSIAN);
        try {
            return exception instanceof ApiException api ? errors.handleApi(api) : errors.handleOther(exception);
        } finally {
            LocaleContextHolder.setLocaleContext(previous);
        }
    }

    private static ErrorData errorData(ApiError error) {
        var data = new ErrorData();
        data.setMessage(error.message());
        data.setTime(error.time());
        data.setDetails(new ErrorData.Details());
        for (var item : error.details()) {
            var detail = new Detail();
            detail.setField(item.field());
            detail.setMessage(item.message());
            data.getDetails().getItem().add(detail);
        }
        return data;
    }
}
