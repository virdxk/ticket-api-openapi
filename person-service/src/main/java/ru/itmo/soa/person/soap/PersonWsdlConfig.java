package ru.itmo.soa.person.soap;

import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;
import org.springframework.core.io.ClassPathResource;
import org.springframework.ws.wsdl.wsdl11.DefaultWsdl11Definition;
import org.springframework.xml.xsd.SimpleXsdSchema;
import ru.itmo.soa.soap.SoapConfig;

@Configuration
class PersonWsdlConfig {
    @Bean
    SimpleXsdSchema personSchema() {
        return new SimpleXsdSchema(new ClassPathResource("soap/person.xsd"));
    }

    @Bean
    DefaultWsdl11Definition person(SoapConfig config) {
        return config.wsdl("person");
    }
}
