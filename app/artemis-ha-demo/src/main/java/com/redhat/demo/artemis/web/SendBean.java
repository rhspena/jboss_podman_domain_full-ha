package com.redhat.demo.artemis.web;

import com.redhat.demo.artemis.jms.QueueMonitorService;

import jakarta.enterprise.context.RequestScoped;
import jakarta.faces.application.FacesMessage;
import jakarta.faces.context.FacesContext;
import jakarta.inject.Inject;
import jakarta.inject.Named;

/**
 * Backing bean for the send page.
 */
@Named("sendBean")
@RequestScoped
public class SendBean {

    @Inject
    private QueueMonitorService queueService;

    private String body = "Hello from Artemis HA demo";
    private int count = 1;
    private int priority = 4;

    public String send() {
        if (body == null || body.isBlank()) {
            FacesContext.getCurrentInstance().addMessage(null,
                    new FacesMessage(FacesMessage.SEVERITY_ERROR, "Message body is required", null));
            return null;
        }
        int safeCount = Math.max(1, Math.min(50, count));
        queueService.send(body.trim(), safeCount, priority);
        FacesContext.getCurrentInstance().addMessage(null,
                new FacesMessage(FacesMessage.SEVERITY_INFO,
                        "Sent " + safeCount + " message(s) to DemoQueue via node " + queueService.currentNode(),
                        null));
        return null;
    }

    public String getBody() {
        return body;
    }

    public void setBody(String body) {
        this.body = body;
    }

    public int getCount() {
        return count;
    }

    public void setCount(int count) {
        this.count = count;
    }

    public int getPriority() {
        return priority;
    }

    public void setPriority(int priority) {
        this.priority = priority;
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
}
