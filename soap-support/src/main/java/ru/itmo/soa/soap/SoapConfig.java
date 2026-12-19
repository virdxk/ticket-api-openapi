package ru.itmo.soa.soap;

import lombok.RequiredArgsConstructor;
import org.springframework.stereotype.Component;
import org.springframework.ws.wsdl.wsdl11.DefaultWsdl11Definition;
import org.springframework.xml.xsd.XsdSchema;

@Component
@RequiredArgsConstructor
public class SoapConfig {
    private final XsdSchema schema;

    public DefaultWsdl11Definition wsdl(String service) {
        var wsdl = new DefaultWsdl11Definition();
        wsdl.setPortTypeName(service + "Port");
        wsdl.setLocationUri("/services");
        wsdl.setTargetNamespace(schema.getTargetNamespace());
        wsdl.setSchema(schema);
        return wsdl;
    }
}
