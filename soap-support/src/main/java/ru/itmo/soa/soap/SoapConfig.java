package ru.itmo.soa.soap;

import lombok.RequiredArgsConstructor;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;
import org.springframework.http.HttpStatus;
import org.springframework.ws.config.annotation.WsConfigurer;
import org.springframework.ws.context.MessageContext;
import org.springframework.ws.server.EndpointInterceptor;
import org.springframework.ws.soap.server.endpoint.interceptor.PayloadValidatingInterceptor;
import org.springframework.ws.wsdl.wsdl11.DefaultWsdl11Definition;
import org.springframework.xml.xsd.XsdSchema;
import org.xml.sax.SAXParseException;
import ru.itmo.soa.common.error.ApiException;

import java.util.List;

import static ru.itmo.soa.common.utils.Constants.ERROR_BODY_INVALID;
import static ru.itmo.soa.common.utils.Constants.ERROR_FIELD_UNKNOWN;
import static ru.itmo.soa.soap.utils.Constants.XSD_MISSING_ELEMENT;
import static ru.itmo.soa.soap.utils.Constants.XSD_NOT_NILLABLE;

@Configuration
@RequiredArgsConstructor
public class SoapConfig implements WsConfigurer {
    private final XsdSchema schema;

    public DefaultWsdl11Definition wsdl(String service) {
        var wsdl = new DefaultWsdl11Definition();
        wsdl.setPortTypeName(service + "Port");
        wsdl.setLocationUri("/services");
        wsdl.setTargetNamespace(schema.getTargetNamespace());
        wsdl.setSchema(schema);
        return wsdl;
    }

    @Override
    public void addInterceptors(List<EndpointInterceptor> interceptors) {
        interceptors.add(requestValidator());
    }

    @Bean
    PayloadValidatingInterceptor requestValidator() {
        var interceptor = new PayloadValidatingInterceptor() {
            @Override
            protected boolean handleRequestValidationErrors(MessageContext context, SAXParseException[] errors) {
                String message = errors[0].getMessage();
                if (message.startsWith(XSD_MISSING_ELEMENT) || message.startsWith(XSD_NOT_NILLABLE)) {
                    throw new ApiException(HttpStatus.UNPROCESSABLE_ENTITY, ERROR_BODY_INVALID);
                }
                throw ApiException.badRequest(ERROR_FIELD_UNKNOWN);
            }
        };
        interceptor.setXsdSchema(schema);
        return interceptor;
    }
}
