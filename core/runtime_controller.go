package main

import (
	"errors"
	"net"
	"sync"
	"sync/atomic"

	"github.com/metacubex/mihomo/hub/route"
)

// runLock owns the session and its reserved port. The Serve goroutine can
// only mark its own instance as stopped, never a replacement generation.
type controllerSession struct {
	addr string
	net.Listener
	mu      sync.Mutex
	clients map[*controllerClient]struct{}
	server  interface {
		Serve(net.Listener) error
		Close() error
	}
	serving   atomic.Bool
	activated bool
}

var localController *controllerSession

func validController(addr string) bool {
	if addr == "" {
		return true
	}
	host, _, err := net.SplitHostPort(addr)
	return err == nil && net.ParseIP(host).IsLoopback() && forwardEndpoint(addr, false)
}

func closeController() {
	if old := localController; old != nil {
		localController = nil
		// Serve might not have registered the listener with Server yet.
		_ = old.Close()
		_ = old.server.Close()
	}
}

func reserveController() error {
	c := currentConfig.Controller
	if c == nil || c.ExternalController == "" {
		closeController()
		return nil
	}
	if !validController(c.ExternalController) {
		return errors.New("external-controller must use loopback")
	}
	if old := localController; old != nil && old.addr == c.ExternalController && (!old.activated || old.serving.Load()) {
		return nil
	}
	srv, ln, err := route.BindEmbeddedHTTP(&route.Config{
		Addr: c.ExternalController, RoutingMark: c.ExternalControllerRoutingMark,
		Secret: c.Secret, DohServer: c.ExternalDohServer,
		// Profiling is outside the router authentication group. Never expose it in app mode.
		IsDebug: false,
		Cors:    route.Cors{AllowOrigins: c.Cors.AllowOrigins, AllowPrivateNetwork: c.Cors.AllowPrivateNetwork},
	})
	if err != nil {
		return errors.New("external-controller did not start")
	}
	closeController()
	localController = &controllerSession{addr: c.ExternalController, Listener: ln, clients: make(map[*controllerClient]struct{}), server: srv}
	return nil
}

func serveController() {
	s := localController
	if !isRunning || s == nil || s.activated {
		return
	}
	s.activated = true
	s.serving.Store(true)
	go func() {
		_ = s.server.Serve(s)
		s.serving.Store(false)
	}()
}

// Server.Close does not track upgraded WebSockets. Retire all connections
// with their session so they cannot stream data from a new subscription.
type controllerClient struct {
	net.Conn
	owner *controllerSession
}

func (s *controllerSession) Accept() (net.Conn, error) {
	c, err := s.Listener.Accept()
	if err != nil {
		return nil, err
	}
	s.mu.Lock()
	defer s.mu.Unlock()
	if s.clients == nil {
		_ = c.Close()
		return nil, net.ErrClosed
	}
	client := &controllerClient{c, s}
	s.clients[client] = struct{}{}
	return client, nil
}

func (s *controllerSession) Close() error {
	s.mu.Lock()
	clients := s.clients
	s.clients = nil
	s.mu.Unlock()
	if clients == nil {
		return nil
	}
	err := s.Listener.Close()
	for c := range clients {
		_ = c.Conn.Close()
	}
	return err
}

func (c *controllerClient) Close() error {
	c.owner.mu.Lock()
	delete(c.owner.clients, c)
	c.owner.mu.Unlock()
	return c.Conn.Close()
}
