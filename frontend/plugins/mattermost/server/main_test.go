package main

import "testing"

func TestTaskPayloadPositional(t *testing.T) {
	payload, ok := taskPayload("Починить биллинг | doska | petr")
	if !ok {
		t.Fatal("ожидалась задача")
	}
	if payload["title"] != "Починить биллинг" {
		t.Fatalf("заголовок: %v", payload["title"])
	}
	if payload["project"] != "doska" {
		t.Fatalf("проект: %v", payload["project"])
	}
	if payload["assignee"] != "petr" {
		t.Fatalf("исполнитель: %v", payload["assignee"])
	}
	if payload["status"] != "todo" {
		t.Fatalf("статус: %v", payload["status"])
	}
	if payload["source"] != "mattermost" {
		t.Fatalf("источник: %v", payload["source"])
	}
}

func TestTaskPayloadSkipsEmptyParts(t *testing.T) {
	payload, ok := taskPayload("Только заголовок")
	if !ok {
		t.Fatal("ожидалась задача")
	}
	if _, has := payload["project"]; has {
		t.Fatalf("пустой проект не должен задавать поле: %v", payload)
	}
	if _, has := payload["assignee"]; has {
		t.Fatalf("пустой исполнитель не должен задавать поле: %v", payload)
	}
}

func TestTaskPayloadEmptyIsRejected(t *testing.T) {
	if _, ok := taskPayload("   "); ok {
		t.Fatal("пустая команда не должна создавать задачу")
	}
}

func TestTitleOfStripsCommand(t *testing.T) {
	if got := titleOf("/task покрасить", "/task"); got != "покрасить" {
		t.Fatalf("аргумент команды: %q", got)
	}
}
