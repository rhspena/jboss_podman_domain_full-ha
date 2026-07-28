package com.redhat.demo.artemis.web;

import java.util.List;

import com.redhat.demo.artemis.jms.MessageView;
import com.redhat.demo.artemis.jms.QueueMonitorService;

import jakarta.enterprise.context.RequestScoped;
import jakarta.faces.application.FacesMessage;
import jakarta.faces.context.FacesContext;
import jakarta.inject.Inject;
import jakarta.inject.Named;

/**
 * Backing bean for the monitor page: browse, mark as read, consume, discard.
 */
@Named("monitorBean")
@RequestScoped
public class MonitorBean {

    @Inject
    private QueueMonitorService queueService;

    public List<MessageView> getPending() {
        return queueService.browsePending();
    }

    public List<MessageView> getRead() {
        return queueService.browseRead();
    }

    public String refresh() {
        info("Refreshed queue snapshot on node " + queueService.currentNode());
        return null;
    }

    public String markAsRead(String messageId) {
        if (queueService.markAsRead(messageId)) {
            info("Marked as read: " + messageId);
        } else {
            warn("Message not found (already consumed?): " + messageId);
        }
        return null;
    }

    public String discard(String messageId) {
        if (queueService.discard(messageId)) {
            info("Discarded pending message: " + messageId);
        } else {
            warn("Could not discard: " + messageId);
        }
        return null;
    }

    public String consumeNext() {
        MessageView view = queueService.consumeNext();
        if (view == null) {
            warn("Queue is empty");
        } else {
            info("Consumed: " + view.getBody());
        }
        return null;
    }

    public String consumeAll() {
        int n = queueService.consumeAllPending(200);
        info("Consumed " + n + " pending message(s)");
        return null;
    }

    public String purgeRead(String messageId) {
        if (queueService.purgeRead(messageId)) {
            info("Removed from read queue: " + messageId);
        } else {
            warn("Read message not found: " + messageId);
        }
        return null;
    }

    public String getNode() {
        return queueService.currentNode();
    }

    public String getHost() {
        return queueService.currentHost();
    }

    public int getPendingCount() {
        return queueService.pendingCount();
    }

    public int getReadCount() {
        return queueService.readCount();
    }

    private void info(String text) {
        FacesContext.getCurrentInstance().addMessage(null,
                new FacesMessage(FacesMessage.SEVERITY_INFO, text, null));
    }

    private void warn(String text) {
        FacesContext.getCurrentInstance().addMessage(null,
                new FacesMessage(FacesMessage.SEVERITY_WARN, text, null));
    }
}
