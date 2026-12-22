package com.uberlite.driversimulator.simulation;

import com.uberlite.driversimulator.model.DriverPosition;
import com.uberlite.driversimulator.model.GeoBounds;
import com.uberlite.driversimulator.util.GeoMath;
import com.uberlite.driversimulator.util.RandomUtils;
import java.util.ArrayList;
import java.util.List;
import java.util.Random;

/**
 * Moves simulated drivers in straight segments toward random targets inside a bounding box.
 * Each call to {@link #nextPositions()} advances every driver by at most {@code stepDegrees}.
 */
public class DriverPathGenerator {

    private static final class DriverState {
        final String id;
        double lat;
        double lng;
        double targetLat;
        double targetLng;

        DriverState(String id, double lat, double lng) {
            this.id = id;
            this.lat = lat;
            this.lng = lng;
        }
    }

    private final GeoBounds bounds;
    private final double stepDegrees;
    private final Random random;
    private final List<DriverState> drivers = new ArrayList<>();

    public DriverPathGenerator(GeoBounds bounds, double stepDegrees, int driverCount, Random random) {
        this.bounds = bounds;
        this.stepDegrees = stepDegrees;
        this.random = random;
        for (int i = 0; i < driverCount; i++) {
            DriverState driver = new DriverState("driver-" + i,
                    RandomUtils.between(random, bounds.minLat(), bounds.maxLat()),
                    RandomUtils.between(random, bounds.minLng(), bounds.maxLng()));
            pickNewTarget(driver);
            drivers.add(driver);
        }
    }

    public List<DriverPosition> nextPositions() {
        List<DriverPosition> positions = new ArrayList<>(drivers.size());
        for (DriverState driver : drivers) {
            advance(driver);
            positions.add(new DriverPosition(driver.id, driver.lat, driver.lng));
        }
        return positions;
    }

    private void advance(DriverState driver) {
        double dLat = driver.targetLat - driver.lat;
        double dLng = driver.targetLng - driver.lng;
        double distance = GeoMath.degreesBetween(driver.lat, driver.lng, driver.targetLat, driver.targetLng);
        if (distance <= stepDegrees) {
            driver.lat = driver.targetLat;
            driver.lng = driver.targetLng;
            pickNewTarget(driver);
            return;
        }
        driver.lat += stepDegrees * dLat / distance;
        driver.lng += stepDegrees * dLng / distance;
    }

    private void pickNewTarget(DriverState driver) {
        driver.targetLat = RandomUtils.between(random, bounds.minLat(), bounds.maxLat());
        driver.targetLng = RandomUtils.between(random, bounds.minLng(), bounds.maxLng());
    }
}
