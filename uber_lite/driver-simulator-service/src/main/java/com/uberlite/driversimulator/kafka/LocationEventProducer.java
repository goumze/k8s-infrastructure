package com.uberlite.driversimulator.kafka;

import com.uberlite.driversimulator.config.SimulatorProperties;
import com.uberlite.driversimulator.model.DriverLocationEvent;
import org.springframework.kafka.core.KafkaTemplate;
import org.springframework.stereotype.Component;

/**
 * Facade over {@link KafkaTemplate} for driver location events. The H3 cell is the message key,
 * and {@link H3Partitioner} (set in {@code application.yml}) maps that cell to a partition.
 */
@Component
public class LocationEventProducer {

    private final KafkaTemplate<String, DriverLocationEvent> kafkaTemplate;
    private final String topic;

    public LocationEventProducer(KafkaTemplate<String, DriverLocationEvent> kafkaTemplate,
                                 SimulatorProperties properties) {
        this.kafkaTemplate = kafkaTemplate;
        this.topic = properties.topic();
    }

    public void publish(DriverLocationEvent event) {
        kafkaTemplate.send(topic, event.getH3Index(), event);
    }
}
