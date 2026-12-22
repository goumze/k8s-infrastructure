package com.uberlite.driversimulator.util;

public final class GeoMath {

    private GeoMath() {
    }

    /** Straight-line distance in degrees; used for step sizing, not for real-world distance. */
    public static double degreesBetween(double lat1, double lng1, double lat2, double lng2) {
        return Math.hypot(lat2 - lat1, lng2 - lng1);
    }
}
