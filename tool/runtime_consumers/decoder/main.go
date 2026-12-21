// Called from audit.py with generated constructor dispatch and synthetic
// values only. No proxy constructors, listener startup or provider I/O.
package main

import (
	"encoding/json"
	"fmt"
	"github.com/metacubex/mihomo/common/structure"
	"github.com/metacubex/mihomo/common/yaml"
	"os"
	"reflect"
	"strings"
)

type record struct {
	Path, Protocol, Declaration, Type, Initial string
	Required                                   bool
}

func inspect(out *[]record, v reflect.Value, path, protocol, tag string, depth int) {
	if depth > 12 {
		panic("unexpected recursive option")
	}
	for v.Kind() == reflect.Pointer {
		if v.IsNil() {
			v = reflect.Zero(v.Type().Elem())
		} else {
			v = v.Elem()
		}
	}
	if v.Kind() != reflect.Struct {
		return
	}
	typ := v.Type()
	for i := 0; i < typ.NumField(); i++ {
		f := typ.Field(i)
		if !f.IsExported() {
			continue
		}
		field := v.Field(i)
		if f.Anonymous && f.Tag.Get(tag) == "" {
			inspect(out, field, path, protocol, tag, depth+1)
			continue
		}
		parts := strings.Split(f.Tag.Get(tag), ",")
		name := parts[0]
		if name == "" || name == "-" {
			continue
		}
		initial := "zero"
		if !field.IsZero() {
			encoded, err := json.Marshal(field.Interface())
			if err != nil {
				panic(err)
			}
			initial = string(encoded)
		} else if field.Kind() == reflect.Pointer || field.Kind() == reflect.Map || field.Kind() == reflect.Slice || field.Kind() == reflect.Interface {
			initial = "nil"
		}
		declaration := strings.TrimPrefix(typ.PkgPath(), "github.com/metacubex/mihomo/") + "." + typ.Name() + "." + f.Name
		sub := path + "/" + name
		*out = append(*out, record{sub, protocol, declaration, field.Type().String(), initial, !strings.Contains(f.Tag.Get(tag), ",omitempty")})
		for field.Kind() == reflect.Slice || field.Kind() == reflect.Map {
			sub += "/*"
			field = reflect.Zero(field.Type().Elem())
		}
		inspect(out, field, sub, protocol, tag, depth+1)
	}
}

func main() {
	data, err := os.ReadFile(os.Args[1])
	if err != nil {
		panic(err)
	}
	var samples map[string][]map[string]any
	if err := yaml.Unmarshal(data, &samples); err != nil {
		panic(err)
	}
	var fields []record
	failed := false
	for section, branches := range options() {
		if len(samples[section]) != len(branches) {
			panic(section + " count mismatch")
		}
		tag := map[string]string{"proxies": "proxy", "proxy-groups": "group", "listeners": "inbound"}[section]
		opt := structure.Option{TagName: tag, WeaklyTypedInput: true}
		if tag != "group" {
			opt.KeyReplacer = structure.DefaultKeyReplacer
		}
		decoder := structure.NewDecoder(opt)
		for _, row := range samples[section] {
			protocol := row["type"].(string)
			targets := branches[protocol]
			if len(targets) == 0 {
				panic("missing or duplicate fixture")
			}
			for idx, target := range targets {
				start := len(fields)
				inspect(&fields, reflect.ValueOf(target), section+"/*", protocol, tag, 0)
				for _, field := range fields[start:] {
					if !field.Required || strings.Count(field.Path, "/") != 2 {
						continue
					}
					key := strings.TrimPrefix(field.Path, section+"/*/")
					omitted := make(map[string]any, len(row))
					for k, v := range row {
						if k != key {
							omitted[k] = v
						}
					}
					if err := decoder.Decode(omitted, options()[section][protocol][idx]); err == nil {
						fmt.Fprintf(os.Stderr, "%s/%s: decoder accepted omitted %s\n", section, protocol, key)
						failed = true
					}
				}
				if err := decoder.Decode(row, target); err != nil {
					fmt.Fprintf(os.Stderr, "%s/%s %T: %v\n", section, protocol, target, err)
					failed = true
				}
			}
			delete(branches, protocol)
		}
	}
	if failed {
		os.Exit(1)
	}
	if err := json.NewEncoder(os.Stdout).Encode(fields); err != nil {
		panic(err)
	}
}
