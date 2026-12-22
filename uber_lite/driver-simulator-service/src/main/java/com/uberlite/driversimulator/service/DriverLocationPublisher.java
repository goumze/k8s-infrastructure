package com.uberlite.driversimulator.service;

import com.uberlite.driversimulator.geo.H3CellIndexer;
import com.uberlite.driversimulator.kafka.LocationEventProducer;
import com.uberlite.driversimulator.model.DriverLocationEvent;
import com.uberlite.driversimulator.model.DriverPosition;
import com.uberlite.driversimulator.simulation.DriverPathGenerator;
import java.util.HashMap;
import java.util.Map;
import org.springframework.scheduling.annotation.Scheduled;
import org.springframework.stereotype.Component;

/** Publishes one location event per driver on every tick, reusing one event object per driver. */
@Component
public class DriverLocationPublisher {

    private final DriverPathGenerator pathGenerator;
    private final H3CellIndexer cellIndexer;
    private final LocationEventProducer producer;
    private final Map<String, DriverLocationEvent> eventPool = new HashMap<>();

    public DriverLocationPublisher(DriverPathGenerator pathGenerator,
                                   H3CellIndexer cellIndexer,
                                   LocationEventProducer producer) {
        this.pathGenerator = pathGenerator;
        this.cellIndexer = cellIndexer;
        this.producer = producer;
    }

    @Scheduled(fixedRateString = "${simulator.tick-interval-ms}")
    public void tick() {
        long now = System.currentTimeMillis();
        for (DriverPosition position : pathGenerator.nextPositions()) {
            String cell = cellIndexer.cellFor(position.lat(), position.lng());
            DriverLocationEvent event = eventPool.computeIfAbsent(position.driverId(), DriverLocationEvent::new);
            event.update(cell, position.lat(), position.lng(), now);
            producer.publish(event);
        }
    }
}
