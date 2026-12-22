package com.uberlite.driversimulator.util;

import java.util.Random;

public final class RandomUtils {

    private RandomUtils() {
    }

    public static double between(Random random, double min, double max) {
        return min + random.nextDouble() * (max - min);
    }
}
