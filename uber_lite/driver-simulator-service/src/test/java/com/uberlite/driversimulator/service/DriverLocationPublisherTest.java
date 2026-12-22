package com.uberlite.driversimulator.service;

import static org.assertj.core.api.Assertions.assertThat;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.times;
import static org.mockito.Mockito.verify;

import com.uber.h3core.H3Core;
import com.uberlite.driversimulator.config.SimulatorProperties;
import com.uberlite.driversimulator.geo.H3CellIndexer;
import com.uberlite.driversimulator.kafka.LocationEventProducer;
import com.uberlite.driversimulator.model.DriverLocationEvent;
import com.uberlite.driversimulator.model.GeoBounds;
import com.uberlite.driversimulator.simulation.DriverPathGenerator;
import java.io.IOException;
import java.util.List;
import java.util.Random;
import org.junit.jupiter.api.Test;
import org.mockito.ArgumentCaptor;

class DriverLocationPublisherTest {

    private static final GeoBounds BOUNDS = new GeoBounds(37.70, 37.82, -122.52, -122.36);

    @Test
    void publishesEachDriverWithItsH3CellAtConfiguredResolution() throws IOException {
        int resolution = 7;
        SimulatorProperties properties = new SimulatorProperties(
                "driver-locations", 4, resolution, 0.0005, 1000, BOUNDS);
        H3CellIndexer indexer = new H3CellIndexer(H3Core.newInstance(), properties);
        DriverPathGenerator generator = new DriverPathGenerator(BOUNDS, 0.0005, 4, new Random(7));
        LocationEventProducer producer = mock(LocationEventProducer.class);

        new DriverLocationPublisher(generator, indexer, producer).tick();

        ArgumentCaptor<DriverLocationEvent> events = ArgumentCaptor.forClass(DriverLocationEvent.class);
        verify(producer, times(4)).publish(events.capture());
        for (DriverLocationEvent event : events.getAllValues()) {
            assertThat(event.getH3Index()).isEqualTo(indexer.cellFor(event.getLat(), event.getLng()));
            assertThat(H3Core.newInstance().getResolution(event.getH3Index())).isEqualTo(resolution);
        }
    }

    @Test
    void reusesOneEventInstancePerDriverAcrossTicks() throws IOException {
        SimulatorProperties properties = new SimulatorProperties(
                "driver-locations", 2, 7, 0.0005, 1000, BOUNDS);
        H3CellIndexer indexer = new H3CellIndexer(H3Core.newInstance(), properties);
        DriverPathGenerator generator = new DriverPathGenerator(BOUNDS, 0.0005, 2, new Random(7));
        LocationEventProducer producer = mock(LocationEventProducer.class);
        DriverLocationPublisher publisher = new DriverLocationPublisher(generator, indexer, producer);

        publisher.tick();
        publisher.tick();

        ArgumentCaptor<DriverLocationEvent> events = ArgumentCaptor.forClass(DriverLocationEvent.class);
        verify(producer, times(4)).publish(events.capture());
        List<DriverLocationEvent> published = events.getAllValues();
        assertThat(published.get(2)).isSameAs(published.get(0));
        assertThat(published.get(3)).isSameAs(published.get(1));
    }
}
