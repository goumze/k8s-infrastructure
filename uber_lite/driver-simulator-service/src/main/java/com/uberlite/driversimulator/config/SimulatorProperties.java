package com.uberlite.driversimulator.config;

import com.uberlite.driversimulator.model.GeoBounds;
import org.springframework.boot.context.properties.ConfigurationProperties;

@ConfigurationProperties("simulator")
public record SimulatorProperties(
        String topic,
        int driverCount,
        int h3Resolution,
        double stepDegrees,
        long tickIntervalMs,
        GeoBounds bounds) {
}
