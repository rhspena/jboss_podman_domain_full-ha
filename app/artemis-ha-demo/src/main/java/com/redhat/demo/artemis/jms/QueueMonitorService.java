package com.redhat.demo.artemis.jms;

import java.util.ArrayList;
import java.util.Collections;
import java.util.Enumeration;
import java.util.List;
import java.util.logging.Level;
import java.util.logging.Logger;

import jakarta.annotation.Resource;
import jakarta.enterprise.context.ApplicationScoped;
import jakarta.inject.Inject;
import jakarta.jms.JMSConsumer;
import jakarta.jms.JMSContext;
import jakarta.jms.JMSException;
import jakarta.jms.Message;
import jakarta.jms.Queue;
import jakarta.jms.QueueBrowser;
import jakarta.jms.TextMessage;

/**
 * Send / browse / consume helpers for DemoQueue.
 * Mark-as-read moves a message from DemoQueue to DemoQueue.Read.
 */
@ApplicationScoped
public class QueueMonitorService {

    private static final Logger LOG = Logger.getLogger(QueueMonitorService.class.getName());
    private static final int BROWSE_LIMIT = 200;

    @Inject
    private JMSContext context;

    @Resource(lookup = "java:/jms/queue/DemoQueue")
    private Queue demoQueue;

    @Resource(lookup = "java:/jms/queue/DemoQueue.Read")
    private Queue readQueue;

    public String currentNode() {
        return System.getProperty("jboss.node.name", "unknown");
    }

    public String currentHost() {
        return System.getProperty("jboss.host.name", "unknown");
    }

    public void send(String body, int count, int priority) {
        String node = currentNode();
        for (int i = 1; i <= count; i++) {
            String text = count == 1 ? body : body + " [" + i + "/" + count + "]";
            context.createProducer()
                    .setPriority(Math.max(0, Math.min(9, priority)))
                    .setProperty("sentFromNode", node)
                    .setProperty("demoSeq", i)
                    .send(demoQueue, text);
        }
        LOG.info(() -> "Sent " + count + " message(s) from node=" + node);
    }

    public List<MessageView> browsePending() {
        return browse(demoQueue, "PENDING");
    }

    public List<MessageView> browseRead() {
        return browse(readQueue, "READ");
    }

    public int pendingCount() {
        return browsePending().size();
    }

    public int readCount() {
        return browseRead().size();
    }

    /**
     * Consume (remove) the next message from the pending queue.
     */
    public MessageView consumeNext() {
        try (JMSConsumer consumer = context.createConsumer(demoQueue)) {
            Message message = consumer.receiveNoWait();
            if (message == null) {
                return null;
            }
            return toView(message, "CONSUMED");
        }
    }

    /**
     * Mark a pending message as read by JMSMessageID: move it to DemoQueue.Read.
     */
    public boolean markAsRead(String messageId) {
        if (messageId == null || messageId.isBlank()) {
            return false;
        }
        String selector = "JMSMessageID = '" + escapeSelector(messageId) + "'";
        try (JMSConsumer consumer = context.createConsumer(demoQueue, selector)) {
            Message message = consumer.receive(2000);
            if (message == null) {
                return false;
            }
            String body = extractBody(message);
            context.createProducer()
                    .setPriority(message.getJMSPriority())
                    .setJMSCorrelationID(message.getJMSCorrelationID())
                    .setProperty("originalMessageId", messageId)
                    .setProperty("readOnNode", currentNode())
                    .setProperty("readAt", System.currentTimeMillis())
                    .send(readQueue, body);
            LOG.info(() -> "Marked as read on node=" + currentNode() + " id=" + messageId);
            return true;
        } catch (JMSException e) {
            throw new IllegalStateException("Failed to mark message as read: " + messageId, e);
        }
    }

    /**
     * Consume (delete) a pending message by id without keeping a read copy.
     */
    public boolean discard(String messageId) {
        if (messageId == null || messageId.isBlank()) {
            return false;
        }
        String selector = "JMSMessageID = '" + escapeSelector(messageId) + "'";
        try (JMSConsumer consumer = context.createConsumer(demoQueue, selector)) {
            Message message = consumer.receive(2000);
            return message != null;
        }
    }

    /**
     * Remove a message from the read queue (cleanup).
     */
    public boolean purgeRead(String messageId) {
        if (messageId == null || messageId.isBlank()) {
            return false;
        }
        String selector = "JMSMessageID = '" + escapeSelector(messageId) + "'";
        try (JMSConsumer consumer = context.createConsumer(readQueue, selector)) {
            return consumer.receive(2000) != null;
        }
    }

    public int consumeAllPending(int max) {
        int n = 0;
        int limit = Math.max(1, Math.min(max, BROWSE_LIMIT));
        try (JMSConsumer consumer = context.createConsumer(demoQueue)) {
            while (n < limit) {
                Message message = consumer.receiveNoWait();
                if (message == null) {
                    break;
                }
                n++;
            }
        }
        return n;
    }

    private List<MessageView> browse(Queue queue, String status) {
        if (queue == null) {
            LOG.warning("Queue injection is null for status=" + status);
            return List.of();
        }
        List<MessageView> views = new ArrayList<>();
        try (QueueBrowser browser = context.createBrowser(queue)) {
            @SuppressWarnings("unchecked")
            Enumeration<Message> messages = browser.getEnumeration();
            int i = 0;
            while (messages.hasMoreElements() && i < BROWSE_LIMIT) {
                views.add(toView(messages.nextElement(), status));
                i++;
            }
        } catch (RuntimeException | JMSException e) {
            // Cluster redistribution / stale browser bindings must not take down the UI
            LOG.log(Level.WARNING, "Browse failed for " + status + " on node=" + currentNode(), e);
            return List.of();
        }
        return Collections.unmodifiableList(views);
    }

    private MessageView toView(Message message, String status) {
        try {
            return new MessageView(
                    message.getJMSMessageID(),
                    message.getJMSCorrelationID(),
                    extractBody(message),
                    message.getJMSPriority(),
                    message.getJMSTimestamp(),
                    message.getJMSRedelivered(),
                    currentNode(),
                    status
            );
        } catch (JMSException e) {
            throw new IllegalStateException("Unable to map JMS message", e);
        }
    }

    private static String extractBody(Message message) throws JMSException {
        if (message instanceof TextMessage textMessage) {
            return textMessage.getText();
        }
        return "[" + message.getClass().getSimpleName() + "]";
    }

    private static String escapeSelector(String value) {
        return value.replace("'", "''");
    }
}
