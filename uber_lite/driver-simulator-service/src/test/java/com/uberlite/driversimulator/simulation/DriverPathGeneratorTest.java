package com.uberlite.driversimulator.simulation;

import static org.assertj.core.api.Assertions.assertThat;

import com.uberlite.driversimulator.model.GeoBounds;
import java.util.Random;
import org.junit.jupiter.api.Test;

class DriverPathGeneratorTest {

    private static final GeoBounds BOUNDS = new GeoBounds(37.70, 37.82, -122.52, -122.36);
    private static final double STEP = 0.0005;

    @Test
    void driversStayInsideBoundsAndMoveAtMostOneStepPerTick() {
        DriverPathGenerator generator = new DriverPathGenerator(BOUNDS, STEP, 5, new Random(42));
        var previous = generator.nextPositions();

        for (int tick = 0; tick < 2_000; tick++) {
            var current = generator.nextPositions();
            for (int i = 0; i < current.size(); i++) {
                var now = current.get(i);
                var before = previous.get(i);
                assertThat(now.lat()).isBetween(BOUNDS.minLat(), BOUNDS.maxLat());
                assertThat(now.lng()).isBetween(BOUNDS.minLng(), BOUNDS.maxLng());
                assertThat(Math.hypot(now.lat() - before.lat(), now.lng() - before.lng()))
                        .isLessThanOrEqualTo(STEP + 1e-12);
            }
            previous = current;
        }
    }
}
