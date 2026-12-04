package ru.itmo.soa.cloud;

import org.springframework.boot.SpringApplication;
import org.springframework.boot.autoconfigure.SpringBootApplication;
import org.springframework.cloud.config.server.EnableConfigServer;
import org.springframework.cloud.netflix.eureka.server.EnableEurekaServer;
import org.springframework.cloud.netflix.zuul.EnableZuulProxy;
import org.springframework.context.annotation.Configuration;
import org.springframework.context.annotation.Profile;

@SpringBootApplication
public class CloudInfraApplication {

    public static void main(String[] args) {
        SpringApplication.run(CloudInfraApplication.class, args);
    }

    @Configuration(proxyBeanMethods = false)
    @Profile("config")
    @EnableConfigServer
    static class ConfigServer {
    }

    @Configuration(proxyBeanMethods = false)
    @Profile("discovery")
    @EnableEurekaServer
    static class DiscoveryServer {
    }

    @Configuration(proxyBeanMethods = false)
    @Profile("gateway")
    @EnableZuulProxy
    static class Gateway {
    }
}
