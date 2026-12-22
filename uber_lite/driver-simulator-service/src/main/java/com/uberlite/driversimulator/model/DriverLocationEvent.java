package com.uberlite.driversimulator.model;

/**
 * Mutable location event, reused across ticks. The publisher keeps one instance per driver and calls
 * {@link #update} on each tick. Kafka serializes the event inside {@code send}, so an instance is safe to
 * reuse once {@code send} returns. Do not retain a reference to it beyond that point.
 */
public final class DriverLocationEvent {

    private final String driverId;
    private String h3Index;
    private double lat;
    private double lng;
    private long timestampMs;

    public DriverLocationEvent(String driverId) {
        this.driverId = driverId;
    }

    public void update(String h3Index, double lat, double lng, long timestampMs) {
        this.h3Index = h3Index;
        this.lat = lat;
        this.lng = lng;
        this.timestampMs = timestampMs;
    }

    public String getDriverId() {
        return driverId;
    }

    public String getH3Index() {
        return h3Index;
    }

    public double getLat() {
        return lat;
    }

    public double getLng() {
        return lng;
    }

    public long getTimestampMs() {
        return timestampMs;
    }
}
