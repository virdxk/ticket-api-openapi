package ru.itmo.soa.person.soap;

import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;
import org.springframework.ws.wsdl.wsdl11.DefaultWsdl11Definition;
import ru.itmo.soa.soap.SoapTransport;

import static ru.itmo.soa.person.utils.Constants.SOAP_NAMESPACE;

@Configuration
class PersonWsdlConfig {
    @Bean
    DefaultWsdl11Definition person() throws Exception {
        return SoapTransport.wsdl("person", SOAP_NAMESPACE);
    }
}
