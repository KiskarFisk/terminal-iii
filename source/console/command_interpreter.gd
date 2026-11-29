class_name CommandInterpreter
extends RefCounted
## Parses command lines and dispatches them to registered commands. One interpreter per terminal.
## Every command carries its syntax and a summary for HELP. Adapted from TERMINAL II.

var console: Console
## NAME -> {"handler": Callable, "syntax": String, "summary": String}
var commands: Dictionary = {}
var order: Array[String] = []


func _init(console_node: Console) -> void:
	console = console_node
	console.command_entered.connect(execute)
	register("HELP", _command_help, "HELP [COMMAND]", "LIST COMMANDS, OR DESCRIBE ONE COMMAND")
	register("CLS", _command_clear, "CLS", "CLEAR THE SCREEN")
	register("STATUS", _command_status, "STATUS", "REPORT TERMINAL STATUS")
	register("ORDERS", _command_orders, "ORDERS", "LIST OUTSTANDING WORK ORDERS")


func register(command_name: String, handler: Callable, syntax: String, summary: String) -> void:
	commands[command_name] = {"handler": handler, "syntax": syntax, "summary": summary}
	if not order.has(command_name):
		order.append(command_name)


func say(text: String, attribute: int = TextBuffer.ATTRIBUTE_NORMAL) -> void:
	console.print_line(text, attribute)


## Split a command line into words; double quotes group words.
static func tokenize(text: String) -> Array[String]:
	var tokens: Array[String] = []
	var current := ""
	var quoted := false
	var has_token := false
	for character in text:
		if character == "\"":
			quoted = not quoted
			has_token = true
		elif character == " " and not quoted:
			if has_token:
				tokens.append(current)
				current = ""
				has_token = false
		else:
			current += character
			has_token = true
	if has_token:
		tokens.append(current)
	return tokens


func execute(text: String) -> void:
	var error := dispatch(text)
	if error != "":
		say(error)


## Run one command line. Returns its error message, or "" on success.
func dispatch(text: String) -> String:
	var tokens := tokenize(text)
	if tokens.is_empty():
		return ""
	var command_name := tokens[0].to_upper()
	if not commands.has(command_name):
		return "BAD COMMAND: %s. TYPE HELP FOR A LIST OF COMMANDS." % command_name
	var result: Variant = commands[command_name]["handler"].call(tokens.slice(1))
	return str(result) if typeof(result) == TYPE_STRING else ""


func _command_help(arguments: Array[String]) -> String:
	if arguments.is_empty():
		for command_name in order:
			say("%s %s" % [command_name.rpad(8), commands[command_name]["summary"]])
		return ""
	var command_name := arguments[0].to_upper()
	if not commands.has(command_name):
		return "NO SUCH COMMAND: %s." % command_name
	say("SYNTAX: " + commands[command_name]["syntax"])
	say(commands[command_name]["summary"])
	return ""


func _command_clear(_arguments: Array[String]) -> String:
	console.clear_screen()
	return ""


func _command_status(_arguments: Array[String]) -> String:
	say("TERMINAL     " + console.designation)
	say("TIME ONLINE  " + Console.format_time(console.elapsed_seconds))
	return ""


func _command_orders(_arguments: Array[String]) -> String:
	say("NO WORK ORDERS OUTSTANDING.")
	return ""
