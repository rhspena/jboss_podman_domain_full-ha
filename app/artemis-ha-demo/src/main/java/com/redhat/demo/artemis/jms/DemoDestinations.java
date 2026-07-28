package com.redhat.demo.artemis.jms;

/**
 * Destinations are defined centrally in domain.xml (full-ha messaging-activemq):
 *   java:/jms/queue/DemoQueue
 *   java:/jms/queue/DemoQueue.Read
 *
 * Kept as a marker type for documentation / future startup hooks.
 */
public final class DemoDestinations {
    private DemoDestinations() {
    }
}
