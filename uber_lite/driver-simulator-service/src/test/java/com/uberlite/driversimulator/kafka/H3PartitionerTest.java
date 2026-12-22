package com.uberlite.driversimulator.kafka;

import static org.assertj.core.api.Assertions.assertThat;

import com.uber.h3core.H3Core;
import java.io.IOException;
import java.util.ArrayList;
import java.util.List;
import java.util.Map;
import java.util.Set;
import org.apache.kafka.common.Cluster;
import org.apache.kafka.common.Node;
import org.apache.kafka.common.PartitionInfo;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;

class H3PartitionerTest {

    private static final String TOPIC = "driver-locations";
    private static final int PARTITIONS = 12;

    private H3Partitioner partitioner;
    private Cluster cluster;
    private H3Core h3;

    @BeforeEach
    void setUp() throws IOException {
        partitioner = new H3Partitioner();
        partitioner.configure(Map.of());
        h3 = H3Core.newInstance();
        Node node = new Node(0, "localhost", 9092);
        List<PartitionInfo> partitions = new ArrayList<>();
        for (int p = 0; p < PARTITIONS; p++) {
            partitions.add(new PartitionInfo(TOPIC, p, node, new Node[] {node}, new Node[] {node}));
        }
        cluster = new Cluster("test", List.of(node), partitions, Set.of(), Set.of());
    }

    @Test
    void sameH3CellAlwaysMapsToSamePartitionWithinRange() {
        String cell = h3.latLngToCellAddress(37.7749, -122.4194, 7);

        int first = partitioner.partition(TOPIC, cell, null, null, null, cluster);
        int second = partitioner.partition(TOPIC, cell, null, null, null, cluster);

        assertThat(first).isEqualTo(second).isBetween(0, PARTITIONS - 1);
    }

    @Test
    void partitionIsUnsignedIndexModuloPartitionCount() {
        String cell = h3.latLngToCellAddress(37.7749, -122.4194, 7);
        long index = h3.stringToH3(cell);

        int partition = partitioner.partition(TOPIC, cell, null, null, null, cluster);

        assertThat(partition).isEqualTo((int) Long.remainderUnsigned(index, PARTITIONS));
    }
}
