package ru.itmo.soa.soap;

import jakarta.annotation.PostConstruct;
import jakarta.validation.ConstraintViolationException;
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

import java.time.OffsetDateTime;
import java.time.format.DateTimeFormatter;
import java.util.List;

import static ru.itmo.soa.common.utils.Constants.ERROR_BODY_INVALID;
import static ru.itmo.soa.soap.utils.Constants.RUSSIAN;

@Component
@RequiredArgsConstructor
public class SoapTransport extends AbstractEndpointExceptionResolver {
    private final MessageSource messages;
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
            if (exception instanceof ApiException api) return errors.handleApi(api);
            if (exception instanceof ConstraintViolationException invalid) {
                var violation = invalid.getConstraintViolations().iterator().next();
                String[] path = violation.getPropertyPath().toString().split("\\.", 3);
                if (path.length < 3) return errors.handleInvalidParameter(invalid);

                var detail = new ApiError.Detail(path[2], violation.getMessage());
                return ResponseEntity.unprocessableEntity().body(ApiError.of(
                        messages.getMessage(ERROR_BODY_INVALID, null, RUSSIAN), List.of(detail)));
            }
            return errors.handleOther(exception);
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
