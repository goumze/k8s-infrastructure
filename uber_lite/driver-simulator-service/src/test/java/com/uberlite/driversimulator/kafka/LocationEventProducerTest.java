package com.uberlite.driversimulator.kafka;

import static org.mockito.ArgumentMatchers.eq;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.verify;

import com.uberlite.driversimulator.config.SimulatorProperties;
import com.uberlite.driversimulator.model.DriverLocationEvent;
import com.uberlite.driversimulator.model.GeoBounds;
import org.junit.jupiter.api.Test;
import org.springframework.kafka.core.KafkaTemplate;

class LocationEventProducerTest {

    @Test
    void sendsEventToConfiguredTopicKeyedByH3Cell() {
        SimulatorProperties properties = new SimulatorProperties(
                "driver-locations", 1, 3, 0.0005, 1000, new GeoBounds(0, 1, 0, 1));
        @SuppressWarnings("unchecked")
        KafkaTemplate<String, DriverLocationEvent> kafkaTemplate = mock(KafkaTemplate.class);
        DriverLocationEvent event = new DriverLocationEvent("driver-0");
        event.update("832a1dfffffffff", 0.5, 0.5, 1L);

        new LocationEventProducer(kafkaTemplate, properties).publish(event);

        verify(kafkaTemplate).send(eq("driver-locations"), eq("832a1dfffffffff"), eq(event));
    }
}
