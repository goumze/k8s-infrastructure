package com.uberlite.driversimulator.config;

import com.uber.h3core.H3Core;
import com.uberlite.driversimulator.simulation.DriverPathGenerator;
import java.io.IOException;
import java.util.Random;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;
import org.springframework.scheduling.annotation.EnableScheduling;

@Configuration
@EnableScheduling
public class SimulatorConfig {

    @Bean
    H3Core h3Core() throws IOException {
        return H3Core.newInstance();
    }

    @Bean
    DriverPathGenerator driverPathGenerator(SimulatorProperties properties) {
        return new DriverPathGenerator(properties.bounds(), properties.stepDegrees(),
                properties.driverCount(), new Random());
    }
}
