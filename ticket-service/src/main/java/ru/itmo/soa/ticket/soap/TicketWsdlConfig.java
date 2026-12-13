package ru.itmo.soa.ticket.soap;

import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;
import org.springframework.ws.wsdl.wsdl11.DefaultWsdl11Definition;
import ru.itmo.soa.soap.SoapTransport;

@Configuration
class TicketWsdlConfig {
    @Bean
    DefaultWsdl11Definition ticket() throws Exception {
        return SoapTransport.wsdl("ticket", TicketEndpoint.NAMESPACE);
    }
}
