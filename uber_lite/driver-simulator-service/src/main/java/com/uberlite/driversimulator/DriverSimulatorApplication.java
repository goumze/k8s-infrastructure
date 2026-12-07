package com.uberlite.driversimulator;

import org.springframework.boot.SpringApplication;
import org.springframework.boot.autoconfigure.SpringBootApplication;

// Module 2: generates driver location events (H3 pathing + async Kafka producer) - logic to be added.
@SpringBootApplication
public class DriverSimulatorApplication {

    public static void main(String[] args) {
        SpringApplication.run(DriverSimulatorApplication.class, args);
    }
}
