package com.uberlite.driversimulator.geo;

import com.uber.h3core.H3Core;
import com.uberlite.driversimulator.config.SimulatorProperties;
import org.springframework.stereotype.Component;

/** Facade over the H3 library that maps coordinates to cells at the configured resolution. */
@Component
public class H3CellIndexer {

    private final H3Core h3;
    private final int resolution;

    public H3CellIndexer(H3Core h3, SimulatorProperties properties) {
        this.h3 = h3;
        this.resolution = properties.h3Resolution();
    }

    public String cellFor(double lat, double lng) {
        return h3.latLngToCellAddress(lat, lng, resolution);
    }
}
