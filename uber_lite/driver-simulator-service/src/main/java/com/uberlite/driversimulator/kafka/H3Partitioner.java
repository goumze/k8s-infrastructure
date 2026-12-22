package com.uberlite.driversimulator.kafka;

import com.uber.h3core.H3Core;
import java.io.IOException;
import java.util.Map;
import java.util.Objects;
import org.apache.kafka.clients.producer.Partitioner;
import org.apache.kafka.common.Cluster;

/**
 * Routes each record to a partition by its H3 cell index, so drivers in the same geographic cell
 * always land on the same partition (Hands On Kafka, Lesson 3). The message key is the H3 address
 * string; it is converted to its 64-bit index with the Uber H3 library.
 *
 * <p>Kafka instantiates partitioners reflectively, so the H3 instance is created in {@link #configure}.
 */
public class H3Partitioner implements Partitioner {

    private H3Core h3;

    @Override
    public void configure(Map<String, ?> configs) {
        try {
            this.h3 = H3Core.newInstance();
        } catch (IOException e) {
            throw new IllegalStateException("Failed to load the H3 native library", e);
        }
    }

    @Override
    public void close() {
        // No resources to release; the H3 core is process-wide.
    }

    @Override
    public int partition(String topic, Object key, byte[] keyBytes,
                         Object value, byte[] valueBytes, Cluster cluster) {
        String h3Address = Objects.requireNonNull(key, "H3 cell key is required").toString();
        long h3Index = h3.stringToH3(h3Address);
        int partitionCount = cluster.partitionCountForTopic(topic);
        // H3 indexes often exceed Long.MAX_VALUE, so use unsigned remainder to stay non-negative.
        return (int) Long.remainderUnsigned(h3Index, partitionCount);
    }
}
