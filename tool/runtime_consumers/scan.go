// Read go list -deps -export -json. Collect actual typed field selections in
// the decoder packages. Reflection, embedding and later runtime effects are
// deliberately not inferred from a field name or a successful YAML round trip.
package main

import (
	"encoding/json"
	"fmt"
	"go/ast"
	"go/importer"
	"go/parser"
	"go/token"
	"go/types"
	"io"
	"os"
	"path/filepath"
	"sort"
	"strings"
)

const root = "github.com/metacubex/mihomo/"

type pkg struct {
	Dir, ImportPath, Export string
	GoFiles                 []string
}

func must(e error) {
	if e != nil {
		panic(e)
	}
}
func main() {
	decoder := json.NewDecoder(os.Stdin)
	all := map[string]pkg{}
	for {
		var p pkg
		e := decoder.Decode(&p)
		if e == io.EOF {
			break
		}
		must(e)
		all[p.ImportPath] = p
	}
	out := map[string][]string{}
	for _, part := range []string{"config", "adapter/outbound", "adapter/outboundgroup", "adapter/provider", "rules/provider", "listener/inbound", "listener/config", "adapter", "listener", "hub/executor", "hub"} {
		p, ok := all[root+part]
		if !ok {
			panic(part)
		}
		fs := token.NewFileSet()
		imp := importer.ForCompiler(fs, "gc", func(path string) (io.ReadCloser, error) { return os.Open(all[path].Export) })
		files := []*ast.File{}
		for _, name := range p.GoFiles {
			f, e := parser.ParseFile(fs, filepath.Join(p.Dir, name), nil, parser.SkipObjectResolution)
			must(e)
			files = append(files, f)
		}
		cfg := types.Config{Importer: imp}
		info := types.Info{Selections: map[*ast.SelectorExpr]*types.Selection{}}
		_, e := cfg.Check(p.ImportPath, fs, files, &info)
		must(e)
		for _, file := range files {
			for _, decl := range file.Decls {
				fn, ok := decl.(*ast.FuncDecl)
				if !ok || fn.Body == nil {
					continue
				}
				ast.Inspect(fn.Body, func(n ast.Node) bool {
					expr, ok := n.(*ast.SelectorExpr)
					if !ok {
						return true
					}
					sel := info.Selections[expr]
					if sel == nil || sel.Kind() != types.FieldVal {
						return true
					}
					field := sel.Obj()
					if field.Pkg() == nil || !strings.HasPrefix(field.Pkg().Path(), root) {
						return true
					}
					recv := sel.Recv()
					for _, idx := range sel.Index()[:len(sel.Index())-1] {
						if ptr, ok := recv.Underlying().(*types.Pointer); ok {
							recv = ptr.Elem()
						}
						recv = recv.Underlying().(*types.Struct).Field(idx).Type()
					}
					if ptr, ok := recv.Underlying().(*types.Pointer); ok {
						recv = ptr.Elem()
					}
					named, ok := recv.(*types.Named)
					if !ok {
						return true
					}
					key := strings.TrimPrefix(field.Pkg().Path(), root) + "." + named.Obj().Name() + "." + field.Name()
					pos := fs.Position(expr.Sel.Pos())
					site := fmt.Sprintf("%s/%s:%d@%s", part, filepath.Base(pos.Filename), pos.Line, fn.Name.Name)
					out[key] = append(out[key], site)
					return true
				})
			}
		}
	}
	for k, v := range out {
		sort.Strings(v)
		out[k] = v
	}
	must(json.NewEncoder(os.Stdout).Encode(out))
}
