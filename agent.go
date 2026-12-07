package main

import (
	"bufio"
	_ "embed"
	"encoding/base64"
	"encoding/json"
	"fmt"
	"io"
	"os/exec"
	"path/filepath"
	"strconv"
	"strings"
	"sync"
	"syscall"
)

// agentMsg is one event from the side agent, addressed to the request that caused it.
type agentMsg struct {
	Req  int
	Kind string // "delta", "tool", "done", "error"
	Text string
}

// Agent is a long-lived headless Claude fed over stream-json, one per question call.
type Agent struct {
	Model     string
	sessionID string
	cmd       *exec.Cmd
	stdin     io.WriteCloser
	events    chan agentMsg
	mu        sync.Mutex
	queue     []int // requests in flight, answered in order
}

func startAgent(req *Request, model, resume string) (*Agent, error) {
	args := []string{"-p", "--name", "huddle [Hdl]", "--model", model, "--effort", "medium",
		"--input-format", "stream-json", "--output-format", "stream-json",
		"--verbose", "--include-partial-messages",
		"--permission-mode", "bypassPermissions",
		"--append-system-prompt", agentPrompt(req)}
	if dir := filepath.Dir(req.TranscriptPath); req.TranscriptPath != "" {
		args = append(args, "--add-dir", dir)
	}
	if resume != "" {
		args = append(args, "--resume", resume)
	}
	cmd := exec.Command("claude", args...)
	cmd.Dir = req.Cwd
	cmd.SysProcAttr = &syscall.SysProcAttr{Setpgid: true}
	stdin, err := cmd.StdinPipe()
	if err != nil {
		return nil, err
	}
	stdout, err := cmd.StdoutPipe()
	if err != nil {
		return nil, err
	}
	if err := cmd.Start(); err != nil {
		return nil, err
	}
	a := &Agent{Model: model, sessionID: resume, cmd: cmd, stdin: stdin, events: make(chan agentMsg, 256)}
	go a.read(stdout)
	return a, nil
}

// Send queues one user message; images go along as real image blocks the assistant can see.
func (a *Agent) Send(req int, text string, images ...string) error {
	var content any = text
	if len(images) > 0 {
		blocks := []map[string]any{{"type": "text", "text": text}}
		for _, path := range images {
			if data, err := pngBytes(path); err == nil {
				blocks = append(blocks, map[string]any{"type": "image", "source": map[string]any{
					"type": "base64", "media_type": "image/png", "data": base64.StdEncoding.EncodeToString(data)}})
			}
		}
		content = blocks
	}
	b, _ := json.Marshal(map[string]any{"type": "user", "message": map[string]any{"role": "user", "content": content}})
	a.mu.Lock()
	a.queue = append(a.queue, req)
	a.mu.Unlock()
	_, err := a.stdin.Write(append(b, '\n'))
	return err
}

func (a *Agent) Busy() bool { a.mu.Lock(); defer a.mu.Unlock(); return len(a.queue) > 0 }

func (a *Agent) Stop() {
	a.stdin.Close()
	if a.cmd.Process != nil {
		syscall.Kill(-a.cmd.Process.Pid, syscall.SIGKILL)
	}
}

func (a *Agent) head() int {
	a.mu.Lock()
	defer a.mu.Unlock()
	if len(a.queue) == 0 {
		return -1
	}
	return a.queue[0]
}

func (a *Agent) read(r io.Reader) {
	sc := bufio.NewScanner(r)
	sc.Buffer(make([]byte, 1<<20), 64<<20)
	textSeen := false
	for sc.Scan() {
		var e struct {
			Type      string `json:"type"`
			Subtype   string `json:"subtype"`
			SessionID string `json:"session_id"`
			IsError   bool   `json:"is_error"`
			Result    string `json:"result"`
			Event     struct {
				Type         string `json:"type"`
				ContentBlock struct {
					Type string `json:"type"`
				} `json:"content_block"`
				Delta struct {
					Type string `json:"type"`
					Text string `json:"text"`
				} `json:"delta"`
			} `json:"event"`
			Message struct {
				Content []struct {
					Type  string         `json:"type"`
					Name  string         `json:"name"`
					Input map[string]any `json:"input"`
				} `json:"content"`
			} `json:"message"`
		}
		if json.Unmarshal(sc.Bytes(), &e) != nil {
			continue
		}
		req := a.head()
		switch e.Type {
		case "system":
			if e.SessionID != "" {
				a.sessionID = e.SessionID
			}
		case "stream_event":
			if e.Event.Type == "content_block_start" && e.Event.ContentBlock.Type == "text" && textSeen {
				a.events <- agentMsg{req, "delta", "\n\n"}
			}
			if e.Event.Type == "content_block_delta" && e.Event.Delta.Type == "text_delta" {
				textSeen = true
				a.events <- agentMsg{req, "delta", e.Event.Delta.Text}
			}
		case "assistant":
			for _, c := range e.Message.Content {
				if c.Type == "tool_use" {
					a.events <- agentMsg{req, "tool", toolLabel(c.Name, c.Input)}
				}
			}
		case "result":
			a.mu.Lock()
			if len(a.queue) > 0 {
				a.queue = a.queue[1:]
			}
			a.mu.Unlock()
			textSeen = false
			if e.IsError {
				a.events <- agentMsg{req, "error", e.Result}
			} else {
				a.events <- agentMsg{req, "done", ""}
			}
		}
	}
	a.mu.Lock()
	pending := a.queue
	a.queue = nil
	a.mu.Unlock()
	for _, req := range pending {
		a.events <- agentMsg{req, "error", "The assistant stopped unexpectedly."}
	}
	close(a.events)
}

func toolLabel(name string, in map[string]any) string {
	for _, k := range []string{"file_path", "pattern", "path"} {
		if v, ok := in[k].(string); ok && v != "" {
			if strings.Contains(v, "/.claude/projects/") {
				v = "the main conversation"
			} else {
				v = filepath.Base(v)
			}
			verb := map[string]string{"Read": "Reading", "Grep": "Searching for", "Glob": "Looking for"}[name]
			if verb == "" {
				verb = name
			}
			return verb + " " + v
		}
	}
	return name
}

func agentPrompt(req *Request) string {
	var qs strings.Builder
	for i, q := range req.Questions {
		kind := "single-select"
		if q.MultiSelect {
			kind = "multi-select"
		}
		h := q.Header
		if h == "" {
			h = fmt.Sprintf("Question %d", i+1)
		}
		fmt.Fprintf(&qs, "Q%d [%s] (%s): %s\n", i+1, h, kind, q.Question)
		for j, o := range q.Options {
			fmt.Fprintf(&qs, "   %c) %s", 'a'+j, o.Label)
			if o.Description != "" {
				fmt.Fprintf(&qs, " - %s", o.Description)
			}
			qs.WriteString("\n")
			if o.Preview != "" {
				fmt.Fprintf(&qs, "      Preview shown to the user for %c:\n", 'a'+j)
				for _, l := range strings.Split(o.Preview, "\n") {
					qs.WriteString("      | " + l + "\n")
				}
			}
		}
	}
	return sidePrompt(req.Cwd, req.TranscriptPath) + "\n\n" + strings.Replace(questionsPrompt, "{{QUESTIONS}}", qs.String(), 1)
}

// reapStale kills side agents left behind by a huddle pane that died without cleaning up: they are orphaned (parent 1).
func reapStale() {
	out, _ := exec.Command("pgrep", "-f", "claude.*--name huddle \\[Hdl\\]").Output()
	for _, f := range strings.Fields(string(out)) {
		pid, err := strconv.Atoi(f)
		if err != nil {
			continue
		}
		if pp, _ := exec.Command("ps", "-o", "ppid=", "-p", f).Output(); strings.TrimSpace(string(pp)) == "1" {
			syscall.Kill(-pid, syscall.SIGKILL)
			syscall.Kill(pid, syscall.SIGKILL)
		}
	}
}

//go:embed prompt/side.md
var sideCore string

//go:embed prompt/questions.md
var questionsPrompt string

func sidePrompt(cwd, transcript string) string {
	return strings.NewReplacer("{{CWD}}", cwd, "{{TRANSCRIPT}}", transcript).Replace(strings.TrimSpace(sideCore))
}
