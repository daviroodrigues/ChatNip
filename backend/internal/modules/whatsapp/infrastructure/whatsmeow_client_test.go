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
