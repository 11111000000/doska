// Плагин Mattermost: трекер обязательств в чате.
//
// Команды: /task <заголовок> [| проект | исполнитель] — завести задачу в
// doska; /tasks — мои открытые задачи. Плагин ходит в doska по REST с
// токеном из DOSKA_TOKEN или из ~/.doska/token (тот же файл, что читает
// плагин в Paseo). Секрет в коде не живёт и в лог не попадает.
package main

import (
	"bytes"
	"encoding/json"
	"fmt"
	"io"
	"net/http"
	"os"
	"path/filepath"
	"strings"
	"time"

	"github.com/mattermost/mattermost/server/public/model"
	"github.com/mattermost/mattermost/server/public/plugin"
)

type Plugin struct {
	plugin.MattermostPlugin
	client *http.Client
}

func (p *Plugin) OnActivate() error {
	p.client = &http.Client{Timeout: 10 * time.Second}
	return nil
}

// tokenPath — тот же путь, что у команды doska token create.
func tokenPath() string {
	home, err := os.UserHomeDir()
	if err != nil || home == "" {
		return ""
	}
	return filepath.Join(home, ".doska", "token")
}

// doskaToken читает токен: переменная окружения, иначе файл.
func doskaToken() string {
	if token := strings.TrimSpace(os.Getenv("DOSKA_TOKEN")); token != "" {
		return token
	}
	path := tokenPath()
	if path == "" {
		return ""
	}
	data, err := os.ReadFile(path)
	if err != nil {
		return ""
	}
	return strings.TrimSpace(string(data))
}

// doskaURL: переменная окружения, затем файл doska (тот же, что читает
// плагин в Paseo), затем адрес развёрнутого сервиса. Ручная настройка
// плагина не нужна.
func doskaURL() string {
	if url := strings.TrimSpace(os.Getenv("DOSKA_URL")); url != "" {
		return strings.TrimRight(url, "/")
	}
	if path := tokenPath(); path != "" {
		if data, err := os.ReadFile(filepath.Join(filepath.Dir(path), "url")); err == nil {
			if url := strings.TrimSpace(string(data)); url != "" {
				return strings.TrimRight(url, "/")
			}
		}
	}
	return "http://127.0.0.1:8500"
}

// api зовёт doska и отдаёт разобранный ответ; ошибка — текстом.
func (p *Plugin) api(method string, path string, body any) (map[string]any, error) {
	token := doskaToken()
	if token == "" {
		return nil, fmt.Errorf("токен doska не настроен: DOSKA_TOKEN или ~/.doska/token")
	}
	var reader io.Reader
	if body != nil {
		encoded, err := json.Marshal(body)
		if err != nil {
			return nil, err
		}
		reader = bytes.NewReader(encoded)
	}
	request, err := http.NewRequest(method, doskaURL()+path, reader)
	if err != nil {
		return nil, err
	}
	request.Header.Set("Authorization", "Bearer "+token)
	if body != nil {
		request.Header.Set("Content-Type", "application/json")
	}
	response, err := p.client.Do(request)
	if err != nil {
		return nil, err
	}
	defer response.Body.Close()
	data, err := io.ReadAll(response.Body)
	if err != nil {
		return nil, err
	}
	var decoded map[string]any
	if len(data) > 0 {
		if err := json.Unmarshal(data, &decoded); err != nil {
			return nil, fmt.Errorf("ответ doska не разобран")
		}
	}
	if response.StatusCode >= 300 {
		message := "doska отказала"
		if failure, ok := decoded["error"].(map[string]any); ok {
			if text, ok := failure["message"].(string); ok {
				message = text
			}
		}
		return nil, fmt.Errorf("%s", message)
	}
	return decoded, nil
}

// taskRef достаёт номер задачи из ответа создания.
func taskRef(decoded map[string]any) string {
	task, ok := decoded["task"].(map[string]any)
	if !ok {
		return ""
	}
	ref, _ := task["ref"].(string)
	return ref
}

// titleOf отрезает саму команду от аргументов: "/task покрасить" -> "покрасить".
func titleOf(command string, word string) string {
	rest := strings.TrimSpace(strings.TrimPrefix(command, word))
	return rest
}

// taskPayload разбирает аргументы команды позиционно:
// "заголовок | проект | исполнитель". Пустые части не задают поле.
func taskPayload(text string) (map[string]any, bool) {
	title := strings.TrimSpace(text)
	if title == "" {
		return nil, false
	}
	parts := strings.Split(title, "|")
	payload := map[string]any{
		"title":  strings.TrimSpace(parts[0]),
		"status": "todo",
		"source": "mattermost",
	}
	if len(parts) > 1 {
		if project := strings.TrimSpace(parts[1]); project != "" {
			payload["project"] = project
		}
	}
	if len(parts) > 2 {
		if assignee := strings.TrimSpace(parts[2]); assignee != "" {
			payload["assignee"] = assignee
		}
	}
	return payload, true
}

func (p *Plugin) createTask(args *model.CommandArgs) (*model.CommandResponse, *model.AppError) {
	text := titleOf(args.Command, "/task")
	payload, ok := taskPayload(text)
	if !ok {
		return ephemeral("Формат: /task заголовок | проект | исполнитель"), nil
	}
	decoded, err := p.api(http.MethodPost, "/api/v1/tasks", payload)
	if err != nil {
		return ephemeral("Не создалось: " + err.Error()), nil
	}
	ref := taskRef(decoded)
	if ref == "" {
		return ephemeral("Задача создана, но номер не вернулся"), nil
	}
	return ephemeral("Задача создана: " + ref), nil
}

func (p *Plugin) listTasks(args *model.CommandArgs) (*model.CommandResponse, *model.AppError) {
	decoded, err := p.api(http.MethodGet, "/api/v1/tasks/mine?limit=20", nil)
	if err != nil {
		return ephemeral("Не прочиталось: " + err.Error()), nil
	}
	items, _ := decoded["items"].([]any)
	if len(items) == 0 {
		return ephemeral("Открытых задач нет"), nil
	}
	lines := make([]string, 0, len(items))
	for _, item := range items {
		task, ok := item.(map[string]any)
		if !ok {
			continue
		}
		ref, _ := task["ref"].(string)
		title, _ := task["title"].(string)
		status, _ := task["status"].(string)
		lines = append(lines, fmt.Sprintf("%s %s (%s)", ref, title, status))
	}
	return ephemeral(strings.Join(lines, "\n")), nil
}

func ephemeral(text string) *model.CommandResponse {
	return &model.CommandResponse{ResponseType: model.CommandResponseTypeEphemeral, Text: text}
}

func (p *Plugin) ExecuteCommand(_ *plugin.Context, args *model.CommandArgs) (*model.CommandResponse, *model.AppError) {
	switch strings.ToLower(strings.TrimSpace(args.Command)) {
	case "/task":
		return p.createTask(args)
	case "/tasks":
		return p.listTasks(args)
	default:
		return ephemeral("Неизвестная команда: /task или /tasks"), nil
	}
}

func main() {
	plugin.ClientMain(&Plugin{})
}
