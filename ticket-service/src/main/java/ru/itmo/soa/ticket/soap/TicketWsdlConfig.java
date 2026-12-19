package ru.itmo.soa.ticket.soap;

import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;
import org.springframework.core.io.ClassPathResource;
import org.springframework.ws.wsdl.wsdl11.DefaultWsdl11Definition;
import org.springframework.xml.xsd.SimpleXsdSchema;
import ru.itmo.soa.soap.SoapConfig;

@Configuration
class TicketWsdlConfig {
    @Bean
    SimpleXsdSchema ticketSchema() {
        return new SimpleXsdSchema(new ClassPathResource("soap/ticket.xsd"));
    }

    @Bean
    DefaultWsdl11Definition ticket(SoapConfig config) {
        return config.wsdl("ticket");
    }
}
