package com.uberlite.driversimulator;

import com.uberlite.driversimulator.config.SimulatorProperties;
import org.springframework.boot.SpringApplication;
import org.springframework.boot.autoconfigure.SpringBootApplication;
import org.springframework.boot.context.properties.EnableConfigurationProperties;

// Module 2: generates driver location events (H3 pathing + async Kafka producer).
@SpringBootApplication
@EnableConfigurationProperties(SimulatorProperties.class)
public class DriverSimulatorApplication {

    public static void main(String[] args) {
        SpringApplication.run(DriverSimulatorApplication.class, args);
    }
}
