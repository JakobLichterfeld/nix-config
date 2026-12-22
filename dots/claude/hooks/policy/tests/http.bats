#!/usr/bin/env bats
# curl and wget: requests that write.

load ../../tests/helpers

@test "a writing request to a remote host is denied" {
  denies 'curl -X DELETE https://api.cloudflare.com/client/v4/zones/x'
  denies "curl -d '{\"a\":1}' https://api.github.com/repos/o/r/issues"
  denies 'curl -sS -XPOST https://api.example.com/x'
  denies 'curl --request PUT https://api.example.com/x'
  denies "curl --json '{\"a\":1}' https://api.example.com/x"
  denies 'curl -F file=@a.txt https://upload.example.com'
  denies 'curl -T a.txt ftp://example.com/'
  denies 'curl -sSfd @body.json https://api.example.com'
  denies "curl \"https://api.example.com/x?a=1&b=2\" --data-raw 'x'"
  denies 'curl -X POST https://api.example.com -H "Origin: http://localhost:3000"'
  denies 'curl -X POST example.com/api'
  denies 'curl -X POST https://localhost.example.com/api'
  denies "wget --post-data 'a=1' https://api.example.com"
  denies 'wget --method=DELETE https://api.example.com/x'
}

@test "a writing request to loopback passes" {
  allows "curl -X POST http://localhost:3000/api -d '{\"a\":1}'"
  allows 'curl -d a=1 127.0.0.1:8080/x'
  allows 'curl -X PUT "http://[::1]:9200/idx"'
}

@test "a reading request passes" {
  allows 'curl -fsSL https://example.com/file.json'
  allows "curl -s https://example.com | tr -d '\\n'"
  allows 'curl -s https://example.com | base64 -d'
  allows 'curl -s https://example.com | grep -F foo | cut -d: -f1'
  allows 'curl -sI https://example.com'
  allows 'curl -X GET https://api.example.com/x'
  allows 'curl -s -o /dev/null -w "%{http_code}" https://example.com'
  allows 'curl -H "X-Test: -d" https://example.com'
  allows 'wget -q https://example.com/a.tar.gz'
}

@test "curl: every option that sends a body or uploads is denied" {
  denies 'curl --data a=1 https://api.example.com'
  denies 'curl --data=a=1 https://api.example.com'
  denies 'curl --data-raw x https://api.example.com'
  denies 'curl --data-binary @file https://api.example.com'
  denies 'curl --data-urlencode a=b https://api.example.com'
  denies 'curl --data-ascii x https://api.example.com'
  denies 'curl --json x https://api.example.com'
  denies 'curl --form a=b https://api.example.com'
  denies 'curl --form-string a=b https://api.example.com'
  denies 'curl --upload-file file https://api.example.com'
  denies 'curl -sT file https://api.example.com'
  denies 'curl -sF a=b https://api.example.com'
  denies '/usr/bin/curl -d x https://api.example.com'
  denies '"curl" -d x https://api.example.com'
  denies 'ls && curl -d x https://api.example.com'
}

@test "curl: every writing method is denied, in both cases and spellings" {
  for method in POST PUT PATCH DELETE post put patch delete; do
    denies "curl -X $method https://api.example.com"
    denies "curl -X$method https://api.example.com"
    denies "curl --request $method https://api.example.com"
    denies "curl --request=$method https://api.example.com"
    denies "curl -sX \"$method\" https://api.example.com"
  done
}

@test "wget: every option that sends a body or sets a writing method is denied" {
  denies 'wget --post-data a=1 https://api.example.com'
  denies 'wget --post-file file https://api.example.com'
  denies 'wget --body-data x --method=PUT https://api.example.com'
  denies 'wget --body-file file https://api.example.com'
  denies 'wget --method POST https://api.example.com'
  denies 'wget --method=patch https://api.example.com'
}

@test "a writing request to loopback passes in every spelling of the host" {
  allows 'curl -d x http://localhost/api'
  allows 'curl -d x localhost:3000'
  allows 'curl -d x https://127.0.0.1:8443/x?a=1'
  allows 'curl -X DELETE "http://[::1]/idx"'
  allows 'wget --post-data x http://localhost:8080/api'
}

@test "a writing request that names a remote host next to loopback is denied" {
  denies 'curl -d x http://localhost:3000 https://api.example.com'
  denies 'curl -d x http://127.0.0.1.example.com/api'
  denies 'curl -d x ftp://localhost.example.com/'
}

@test "a reading method and options that only look alike pass" {
  allows 'curl -X HEAD https://example.com'
  allows 'curl --request GET https://example.com'
  allows 'curl -L -O https://example.com/a.tar.gz'
  allows 'curl --header "X: y" https://example.com'
  allows 'curl --dump-header - https://example.com'
  allows 'wget --method=GET https://example.com'
  allows 'wget --debug https://example.com'
  allows 'cat curl.log'
}
