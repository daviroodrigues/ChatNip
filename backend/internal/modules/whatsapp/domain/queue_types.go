package domain

import (
	"encoding/json"
	"strings"
	"time"
)

const QueueSchemaVersion = "1.0"

type EventEnvelope struct {
	SchemaVersion string      `json:"schema_version"`
	EventType     string      `json:"event_type"`
	CorrelationID string      `json:"correlation_id,omitempty"`
	Timestamp     time.Time   `json:"timestamp"`
	TenantID      string      `json:"tenant_id,omitempty"`
	SessionID     string      `json:"session_id,omitempty"`
	Data          interface{} `json:"data"`
}

type CommandEnvelope struct {
	SchemaVersion string          `json:"schema_version"`
	CommandType   string          `json:"command_type"`
	CorrelationID string          `json:"correlation_id"`
	Timestamp     time.Time       `json:"timestamp"`
	TenantID      string          `json:"tenant_id,omitempty"`
	SessionID     string          `json:"session_id"`
	Data          json.RawMessage `json:"data"`
}

func NewEventEnvelope(eventType, correlationID, tenantID, sessionID string, data interface{}) EventEnvelope {
	return EventEnvelope{
		SchemaVersion: QueueSchemaVersion,
		EventType:     eventType,
		CorrelationID: correlationID,
		Timestamp:     time.Now().UTC(),
		TenantID:      tenantID,
		SessionID:     sessionID,
		Data:          data,
	}
}

type PriorityTier string

const (
	PriorityRealtime    PriorityTier = "realtime"
	PriorityInteractive PriorityTier = "interactive"
	PriorityBulk        PriorityTier = "bulk"
)

type SendMessagePayload struct {
	CorrelationID     string       `json:"correlation_id"`
	SessionID         string       `json:"session_id"`
	RemoteJID         string       `json:"jid"`
	TargetType        string       `json:"target_type,omitempty"`
	Text              string       `json:"message"`
	IsGroup           bool         `json:"is_group"`
	IsPriority        bool         `json:"is_priority"`
	PriorityTier      PriorityTier `json:"priority_tier,omitempty"`
	MediaURL          string       `json:"media_url,omitempty"`
	MediaType         string `json:"media_type,omitempty"`
	IsPTT             bool   `json:"is_ptt,omitempty"`
	IsGIF             bool   `json:"is_gif,omitempty"`
	FileName          string `json:"file_name,omitempty"`
	Duration          uint32 `json:"duration,omitempty"`
	Waveform          []byte `json:"waveform,omitempty"`
	QuotedMsgID       string `json:"quoted_msg_id,omitempty"`
	QuotedParticipant string `json:"quoted_participant,omitempty"`
	Action            string `json:"action,omitempty"`
	TargetMsgID       string `json:"target_msg_id,omitempty"`
	TargetParticipant string `json:"target_participant,omitempty"`
	Reaction          string `json:"reaction,omitempty"`
	PresenceState     string `json:"presence_state,omitempty"`
	MediaFilePath     string `json:"-"`
	MediaFileSize     int64  `json:"-"`
	MediaMimeType     string `json:"-"`
	BatchReadMsgID    string `json:"-"`
}

func (p SendMessagePayload) EffectivePriorityTier() PriorityTier {
	switch PriorityTier(strings.ToLower(strings.TrimSpace(string(p.PriorityTier)))) {
	case PriorityRealtime, "fast":
		return PriorityRealtime
	case PriorityInteractive:
		return PriorityInteractive
	case PriorityBulk, "standard", "normal":
		return PriorityBulk
	}
	if p.IsPriority {
		return PriorityRealtime
	}
	return PriorityBulk
}

func (p SendMessagePayload) IsBroadcastOrChannelTarget() bool {
	return p.Action == "status" ||
		p.TargetType == "status" ||
		p.TargetType == "newsletter" ||
		p.TargetType == "channel" ||
		p.RemoteJID == "status@broadcast" ||
		strings.HasSuffix(p.RemoteJID, "@newsletter")
}

type MessageSendingData struct {
	SessionID string `json:"session_id"`
	JID       string `json:"jid"`
	Status    string `json:"status"`
}

type MessageSendingEvent struct {
	SchemaVersion string             `json:"schema_version,omitempty"`
	EventType     string             `json:"event_type"`
	CorrelationID string             `json:"correlation_id"`
	Timestamp     time.Time          `json:"timestamp"`
	Data          MessageSendingData `json:"data"`
}

type MediaUpdatedData struct {
	MessageID  string `json:"message_id"`
	SessionID  string `json:"session_id"`
	TenantID   string `json:"tenant_id,omitempty"`
	MediaID    string `json:"media_id,omitempty"`
	MediaType  string `json:"media_type"`
	Mimetype   string `json:"mimetype,omitempty"`
	FileLength uint64 `json:"file_length,omitempty"`
	FileName   string `json:"file_name,omitempty"`
	Status     string `json:"status"`
	Error      string `json:"error,omitempty"`
}

type MessageSentData struct {
	MessageID string `json:"message_id"`
	SessionID string `json:"session_id"`
	JID       string `json:"jid"`
	Status    string `json:"status"`
}

type MessageSentEvent struct {
	SchemaVersion string          `json:"schema_version,omitempty"`
	EventType     string          `json:"event_type"`
	CorrelationID string          `json:"correlation_id"`
	Timestamp     time.Time       `json:"timestamp"`
	Data          MessageSentData `json:"data"`
}

type MessageFailedData struct {
	SessionID    string `json:"session_id"`
	JID          string `json:"jid"`
	ErrorCode    string `json:"error_code"`
	ErrorMessage string `json:"error_message"`
}

type MessageFailedEvent struct {
	SchemaVersion string            `json:"schema_version,omitempty"`
	EventType     string            `json:"event_type"`
	CorrelationID string            `json:"correlation_id"`
	Timestamp     time.Time         `json:"timestamp"`
	Data          MessageFailedData `json:"data"`
}

type CreateGroupPayload struct {
	CorrelationID string   `json:"correlation_id"`
	SessionID     string   `json:"session_id"`
	Name          string   `json:"name"`
	Participants  []string `json:"participants"`
}

type GroupCreatedData struct {
	GroupJID  string `json:"group_jid"`
	SessionID string `json:"session_id"`
	Name      string `json:"name"`
}

type GroupCreatedEvent struct {
	EventType     string           `json:"event_type"`
	CorrelationID string           `json:"correlation_id"`
	Timestamp     time.Time        `json:"timestamp"`
	Data          GroupCreatedData `json:"data"`
}

type GroupFailedData struct {
	SessionID    string `json:"session_id"`
	Name         string `json:"name"`
	ErrorCode    string `json:"error_code"`
	ErrorMessage string `json:"error_message"`
}

type GroupFailedEvent struct {
	EventType     string          `json:"event_type"`
	CorrelationID string          `json:"correlation_id"`
	Timestamp     time.Time       `json:"timestamp"`
	Data          GroupFailedData `json:"data"`
}
