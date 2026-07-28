package com.redhat.demo.artemis.jms;

import java.io.Serializable;
import java.time.Instant;

/**
 * Lightweight view of a JMS message for the monitor UI.
 */
public class MessageView implements Serializable {

    private static final long serialVersionUID = 1L;

    private final String messageId;
    private final String correlationId;
    private final String body;
    private final int priority;
    private final long timestamp;
    private final boolean redelivered;
    private final String nodeSeenOn;
    private String status;

    public MessageView(String messageId, String correlationId, String body, int priority,
                       long timestamp, boolean redelivered, String nodeSeenOn, String status) {
        this.messageId = messageId;
        this.correlationId = correlationId;
        this.body = body;
        this.priority = priority;
        this.timestamp = timestamp;
        this.redelivered = redelivered;
        this.nodeSeenOn = nodeSeenOn;
        this.status = status;
    }

    public String getMessageId() {
        return messageId;
    }

    public String getCorrelationId() {
        return correlationId;
    }

    public String getBody() {
        return body;
    }

    public int getPriority() {
        return priority;
    }

    public long getTimestamp() {
        return timestamp;
    }

    public String getTimestampIso() {
        return Instant.ofEpochMilli(timestamp).toString();
    }

    public boolean isRedelivered() {
        return redelivered;
    }

    public String getNodeSeenOn() {
        return nodeSeenOn;
    }

    public String getStatus() {
        return status;
    }

    public void setStatus(String status) {
        this.status = status;
    }
}
