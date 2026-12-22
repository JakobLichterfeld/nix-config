#!/usr/bin/env bats
# The tool call itself: which tool it comes from, and what happens when it cannot be read.

load ../../tests/helpers

@test "a call without a readable command is denied" {
  expect_decision deny ''
  expect_decision deny 'not json'
  expect_decision deny '{}'
  expect_decision deny '{"tool_name": "Bash", "tool_input": {}}'
  expect_decision deny '{"tool_name": "Bash", "tool_input": {"command": 7}}'
  expect_decision deny '{"tool_name": "Bash", "tool_input": {"command": ""}}'
  expect_decision deny '{"tool_name": "Monitor", "tool_input": {}}'
}

@test "a command is checked without a session directory too" {
  expect_decision deny '{"tool_name": "Bash", "tool_input": {"command": "sudo ls"}}'
  expect_decision allow '{"tool_name": "Bash", "tool_input": {"command": "ls"}}'
}

@test "Monitor: a command is checked like one of the Bash tool" {
  tool=Monitor denies 'sudo ls'
  tool=Monitor allows 'ls'
}

# No shell command exists then, so there is nothing to check
@test "Monitor: watching a WebSocket passes" {
  expect_decision allow '{"tool_name": "Monitor", "tool_input": {"ws": "ws://localhost:1234"}}'
}

@test "Monitor: a command next to a WebSocket is still checked" {
  expect_decision deny '{"tool_name": "Monitor", "tool_input": {"ws": "ws://localhost:1234", "command": "sudo ls"}}'
}

@test "the terminal tool: a command is checked like one of the Bash tool" {
  tool=mcp__terminal__run_in_terminal denies 'sudo ls'
  tool=mcp__terminal__run_in_terminal allows 'ls'
}

# The file tools are checked for their path only
@test "a file tool without a path passes" {
  expect_decision allow '{"tool_name": "Read", "tool_input": {}}'
  expect_decision allow '{"tool_name": "Grep", "tool_input": {"pattern": "x"}}'
  expect_decision allow '{"tool_name": "Read", "tool_input": "no object"}'
}
