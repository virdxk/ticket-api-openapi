package ru.itmo.soa.soap;

import com.fasterxml.jackson.core.JsonProcessingException;
import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import jakarta.validation.Validator;
import org.springframework.context.MessageSource;
import org.springframework.context.i18n.LocaleContextHolder;
import org.springframework.http.HttpStatus;
import org.springframework.http.ResponseEntity;
import org.springframework.stereotype.Component;
import org.springframework.ws.context.MessageContext;
import org.springframework.ws.server.endpoint.AbstractEndpointExceptionResolver;
import org.springframework.ws.soap.SoapMessage;
import org.springframework.ws.wsdl.wsdl11.DefaultWsdl11Definition;
import org.springframework.xml.xsd.SimpleXsdSchema;
import org.springframework.core.io.ClassPathResource;
import org.w3c.dom.Document;
import org.w3c.dom.Element;
import javax.xml.XMLConstants;
import javax.xml.parsers.DocumentBuilderFactory;
import javax.xml.parsers.ParserConfigurationException;
import javax.xml.transform.TransformerFactory;
import javax.xml.transform.TransformerException;
import javax.xml.transform.dom.DOMSource;
import java.nio.charset.StandardCharsets;
import java.util.ArrayList;
import java.util.Base64;
import java.util.List;
import java.util.Locale;
import java.util.Set;
import ru.itmo.soa.common.error.ApiError;
import ru.itmo.soa.common.error.ApiException;
import ru.itmo.soa.common.error.ApiExceptionHandler;
import static ru.itmo.soa.common.utils.Constants.*;

@Component
public class SoapTransport extends AbstractEndpointExceptionResolver {
    private static final String FAULT_NS = "urn:soa:lab4:fault";
    private static final Locale RUSSIAN = Locale.forLanguageTag("ru");
    private static final Set<String> NUMBERS = Set.of("x", "y", "price", "capacity");

    private final ObjectMapper json;
    private final Validator validator;
    private final MessageSource messages;
    private final ApiExceptionHandler errors;

    public SoapTransport(ObjectMapper json, Validator validator, MessageSource messages, ApiExceptionHandler errors) {
        this.json = json;
        this.validator = validator;
        this.messages = messages;
        this.errors = errors;
        setOrder(0);
    }

    public static DefaultWsdl11Definition wsdl(String service, String namespace) throws Exception {
        var schema = new SimpleXsdSchema(new ClassPathResource("soap/" + service + ".xsd"));
        schema.afterPropertiesSet();
        var wsdl = new DefaultWsdl11Definition();
        wsdl.setPortTypeName(service + "Port");
        wsdl.setLocationUri("/services");
        wsdl.setTargetNamespace(namespace);
        wsdl.setSchema(schema);
        return wsdl;
    }

    public <T> T body(Element request, Class<T> type) {
        Element raw = child(request, "restBody");
        T value;
        try {
            if (raw != null) {
                byte[] bytes = Base64.getDecoder().decode(raw.getTextContent());
                value = json.readValue(new String(bytes, StandardCharsets.UTF_8), type);
            } else {
                Element body = child(request, "body");
                value = body == null ? null : json.treeToValue(object(body), type);
            }
        } catch (IllegalArgumentException | JsonProcessingException e) {
            throw ApiException.badRequest(ERROR_FIELD_UNKNOWN);
        }
        if (value == null) {
            throw ApiException.badRequest(ERROR_FIELD_UNKNOWN);
        }
        var violations = validator.validate(value);
        if (!violations.isEmpty()) {
            var violation = violations.iterator().next();
            throw new InvalidBody(ApiError.of(messages.getMessage(ERROR_BODY_INVALID, null, RUSSIAN),
                    List.of(new ApiError.Detail(violation.getPropertyPath().toString(), violation.getMessage()))));
        }
        return value;
    }

    public static String text(Element request, String name) {
        Element child = child(request, name);
        return child == null ? "" : child.getTextContent();
    }

    public static long id(Element request, String name) {
        return number(request, name, 0, Long.MAX_VALUE);
    }

    public static int page(Element request) {
        return (int) number(request, "page", 1, Integer.MAX_VALUE);
    }

    public static int size(Element request) {
        return (int) number(request, "size", 20, 100);
    }

    private static long number(Element request, String name, int fallback, long max) {
        String value = text(request, name);
        if (fallback > 0 && value.isEmpty()) {
            return fallback;
        }
        long number;
        try {
            number = fallback > 0 ? Integer.parseInt(value.strip()) : Long.parseLong(value.strip());
        } catch (NumberFormatException e) {
            throw ApiException.badRequest(ERROR_PARAM_VALUE, name, value);
        }
        if (number < 1 || number > max) {
            throw ApiException.badRequest(ERROR_PARAM_CONSTRAINTS, name, "1–" + max);
        }
        return number;
    }

    public static List<String> values(Element request, String name) {
        var values = new ArrayList<String>();
        for (var node = request.getFirstChild(); node != null; node = node.getNextSibling()) {
            if (node instanceof Element element && name.equals(element.getLocalName())) {
                values.add(element.getTextContent());
            }
        }
        return values;
    }

    public Element reply(Element request, Object value) {
        Document document = document();
        String operation = request.getLocalName().replaceFirst("Request$", "Response");
        Element root = document.createElementNS(request.getNamespaceURI(), operation);
        if (value != null) {
            append(root, "data", json.valueToTree(value));
        }
        return root;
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
            var detail = document().createElementNS(FAULT_NS, "error");
            append(detail, "status", json.valueToTree(response.getStatusCode().value()));
            append(detail, "data", json.valueToTree(error));
            TransformerFactory.newDefaultInstance().newTransformer()
                    .transform(new DOMSource(detail), fault.addFaultDetail().getResult());
            return true;
        } catch (TransformerException e) {
            throw new IllegalStateException("Cannot write SOAP fault", e);
        } finally {
            LocaleContextHolder.setLocaleContext(previous);
        }
    }

    private JsonNode object(Element parent) throws JsonProcessingException {
        var result = json.createObjectNode();
        for (var node = parent.getFirstChild(); node != null; node = node.getNextSibling()) {
            if (!(node instanceof Element element)) {
                continue;
            }
            String name = element.getLocalName();
            if ("true".equals(element.getAttributeNS(XMLConstants.W3C_XML_SCHEMA_INSTANCE_NS_URI, "nil"))
                    || "1".equals(element.getAttributeNS(XMLConstants.W3C_XML_SCHEMA_INSTANCE_NS_URI, "nil"))) {
                result.putNull(name);
            } else if ("coordinates".equals(name) || "venue".equals(name)) {
                result.set(name, object(element));
            } else if (NUMBERS.contains(name)) {
                var number = json.readTree(element.getTextContent());
                if (number == null || !number.isNumber()) {
                    throw ApiException.badRequest(ERROR_FIELD_UNKNOWN);
                }
                result.set(name, number);
            } else {
                result.put(name, element.getTextContent());
            }
        }
        return result;
    }

    private static Element child(Element parent, String name) {
        for (var node = parent.getFirstChild(); node != null; node = node.getNextSibling()) {
            if (node instanceof Element element && name.equals(element.getLocalName())) {
                return element;
            }
        }
        return null;
    }

    private static void append(Element parent, String name, JsonNode value) {
        Document document = parent.getOwnerDocument();
        Element element = document.createElementNS(parent.getNamespaceURI(), name);
        parent.appendChild(element);
        if (value.isNull()) {
            element.setAttributeNS(XMLConstants.W3C_XML_SCHEMA_INSTANCE_NS_URI, "xsi:nil", "true");
        } else if (value.isArray()) {
            value.forEach(item -> append(element, "item", item));
        } else if (value.isObject()) {
            value.fields().forEachRemaining(field -> append(element, field.getKey(), field.getValue()));
        } else {
            element.setTextContent(value.asText());
        }
    }

    private static Document document() {
        try {
            return DocumentBuilderFactory.newDefaultInstance().newDocumentBuilder().newDocument();
        } catch (ParserConfigurationException e) {
            throw new IllegalStateException(e);
        }
    }

    private static final class InvalidBody extends RuntimeException {
        private final ApiError error;

        private InvalidBody(ApiError error) {
            this.error = error;
        }
    }
}
