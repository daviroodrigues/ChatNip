package infrastructure

import (
	"chatnip/internal/modules/whatsapp/domain"
	"testing"
	"time"

	"go.mau.fi/whatsmeow/proto/waE2E"
	"go.mau.fi/whatsmeow/types"
	"go.mau.fi/whatsmeow/types/events"
	"google.golang.org/protobuf/proto"
)

func TestMapMessageEvent_IncludesSenderAndPhone(t *testing.T) {
	adapter := &WhatsMeowAdapter{}
	now := time.Now().UTC()

	t.Run("PN sender populates SenderJID and SenderPhone", func(t *testing.T) {
		evt := &events.Message{
			Info: types.MessageInfo{
				ID:        "msg-1",
				Timestamp: now,
				PushName:  "Alice",
				MessageSource: types.MessageSource{
					Chat:   types.NewJID("553499998888", types.DefaultUserServer),
					Sender: types.NewJID("553499998888", types.DefaultUserServer),
				},
			},
			Message: &waE2E.Message{Conversation: proto.String("Oi")},
		}

		mapped, ok := adapter.mapMessageEvent(evt).(domain.MessageEvent)
		if !ok {
			t.Fatal("expected domain.MessageEvent")
		}
		if mapped.SenderJID != "553499998888@s.whatsapp.net" {
			t.Fatalf("unexpected SenderJID: %q", mapped.SenderJID)
		}
		if mapped.SenderPhone != "553499998888" {
			t.Fatalf("unexpected SenderPhone: %q", mapped.SenderPhone)
		}
		if mapped.ChatJID != "553499998888@s.whatsapp.net" {
			t.Fatalf("unexpected ChatJID: %q", mapped.ChatJID)
		}
	})

	t.Run("LID sender extracts SenderPhone from SenderAlt", func(t *testing.T) {
		evt := &events.Message{
			Info: types.MessageInfo{
				ID:        "msg-2",
				Timestamp: now,
				PushName:  "Bob",
				MessageSource: types.MessageSource{
					Chat:      types.NewJID("123456789", types.HiddenUserServer),
					Sender:    types.NewJID("123456789", types.HiddenUserServer),
					SenderAlt: types.NewJID("553499998888", types.DefaultUserServer),
				},
			},
			Message: &waE2E.Message{Conversation: proto.String("Olá")},
		}

		mapped, ok := adapter.mapMessageEvent(evt).(domain.MessageEvent)
		if !ok {
			t.Fatal("expected domain.MessageEvent")
		}
		if mapped.SenderJID != "123456789@lid" {
			t.Fatalf("unexpected SenderJID: %q", mapped.SenderJID)
		}
		if mapped.SenderAltJID != "553499998888@s.whatsapp.net" {
			t.Fatalf("unexpected SenderAltJID: %q", mapped.SenderAltJID)
		}
		if mapped.SenderPhone != "553499998888" {
			t.Fatalf("unexpected SenderPhone: %q", mapped.SenderPhone)
		}
	})
}

func TestParseRecipientJID_StripsDevicePart(t *testing.T) {
	cases := []struct {
		name string
		in   string
		want string
	}{
		{name: "lid with device part", in: "184220307726574:90@lid", want: "184220307726574@lid"},
		{name: "pn with device part", in: "553499998888:1@s.whatsapp.net", want: "553499998888@s.whatsapp.net"},
		{name: "pn without device part", in: "553499998888@s.whatsapp.net", want: "553499998888@s.whatsapp.net"},
		{name: "group jid unchanged", in: "120363025000000000@g.us", want: "120363025000000000@g.us"},
		{name: "newsletter jid unchanged", in: "120363025000000000@newsletter", want: "120363025000000000@newsletter"},
	}

	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			got, err := parseRecipientJID(tc.in)
			if err != nil {
				t.Fatalf("unexpected error: %v", err)
			}
			if got.String() != tc.want {
				t.Fatalf("got %q, want %q", got.String(), tc.want)
			}
		})
	}
}

func TestBuildContextInfo(t *testing.T) {
	if got := buildContextInfo("", "553499998888@s.whatsapp.net"); got != nil {
		t.Fatalf("expected nil ContextInfo for empty quotedID, got %+v", got)
	}

	t.Run("omits Participant when quotedParticipant is empty", func(t *testing.T) {
		got := buildContextInfo("wamid-123", "")
		if got == nil {
			t.Fatal("expected non-nil ContextInfo")
		}
		if got.GetStanzaID() != "wamid-123" {
			t.Fatalf("unexpected StanzaID: %q", got.GetStanzaID())
		}
		if got.Participant != nil {
			t.Fatalf("expected nil Participant when empty, got %q", *got.Participant)
		}
	})

	t.Run("normalizes quotedParticipant stripping device part", func(t *testing.T) {
		got := buildContextInfo("wamid-456", "553499998888:1@s.whatsapp.net")
		if got == nil {
			t.Fatal("expected non-nil ContextInfo")
		}
		if got.GetStanzaID() != "wamid-456" {
			t.Fatalf("unexpected StanzaID: %q", got.GetStanzaID())
		}
		if got.Participant == nil || *got.Participant != "553499998888@s.whatsapp.net" {
			t.Fatalf("expected normalized Participant, got %v", got.Participant)
		}
	})
}

func TestMapMessageEvent_ExtractsQuotedInfo(t *testing.T) {
	adapter := &WhatsMeowAdapter{}
	now := time.Now().UTC()

	t.Run("extended text reply extracts quoted_msg_id and normalizes quoted_participant", func(t *testing.T) {
		evt := &events.Message{
			Info: types.MessageInfo{
				ID:        "msg-reply-1",
				Timestamp: now,
				MessageSource: types.MessageSource{
					Chat:   types.NewJID("120363025000000000", types.GroupServer),
					Sender: types.NewJID("553488887777", types.DefaultUserServer),
				},
			},
			Message: &waE2E.Message{
				ExtendedTextMessage: &waE2E.ExtendedTextMessage{
					Text: proto.String("Respondendo"),
					ContextInfo: &waE2E.ContextInfo{
						StanzaID:    proto.String("orig-wamid-1"),
						Participant: proto.String("553499998888:1@s.whatsapp.net"),
					},
				},
			},
		}

		mapped, ok := adapter.mapMessageEvent(evt).(domain.MessageEvent)
		if !ok {
			t.Fatal("expected domain.MessageEvent")
		}
		if mapped.QuotedMsgID != "orig-wamid-1" {
			t.Fatalf("unexpected QuotedMsgID: %q", mapped.QuotedMsgID)
		}
		if mapped.QuotedParticipant != "553499998888@s.whatsapp.net" {
			t.Fatalf("unexpected QuotedParticipant: %q", mapped.QuotedParticipant)
		}
	})

	t.Run("image reply extracts quoted_msg_id", func(t *testing.T) {
		evt := &events.Message{
			Info: types.MessageInfo{
				ID:        "msg-reply-2",
				Timestamp: now,
				MessageSource: types.MessageSource{
					Chat:   types.NewJID("553499998888", types.DefaultUserServer),
					Sender: types.NewJID("553499998888", types.DefaultUserServer),
				},
			},
			Message: &waE2E.Message{
				ImageMessage: &waE2E.ImageMessage{
					Caption: proto.String("Foto em resposta"),
					ContextInfo: &waE2E.ContextInfo{
						StanzaID: proto.String("orig-wamid-2"),
					},
				},
			},
		}

		mapped, ok := adapter.mapMessageEvent(evt).(domain.MessageEvent)
		if !ok {
			t.Fatal("expected domain.MessageEvent")
		}
		if mapped.QuotedMsgID != "orig-wamid-2" {
			t.Fatalf("unexpected QuotedMsgID: %q", mapped.QuotedMsgID)
		}
		if mapped.QuotedParticipant != "" {
			t.Fatalf("expected empty QuotedParticipant, got %q", mapped.QuotedParticipant)
		}
	})
}
