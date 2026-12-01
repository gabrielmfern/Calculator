#import "Basic";
Math :: #import "Math";
#import "File";
#import "String";
#import "GL";
#import "forbear";

#if OS == .MACOS {
    #import "Objective_C";
} else #if OS == .WINDOWS {
    #import "Windows";
}

Operator :: enum { NONE; ADD; SUBTRACT; MULTIPLY; DIVIDE; EXPONENTIATE; };
is_operator :: (char: u8) -> bool {
    return is_any(char, "+-*x/^");
}
OPERATOR_PRECEDENCE  :: s64.[0, 1, 1, 2, 2, 3];
Expression_Node_Kind :: enum {
    BINARY;
    OPEARTOR;
    NUMBER;
}
Expression_Node      :: struct {
    kind: Expression_Node_Kind;
    union {
        number: float64;
        op:     Operator;
        binary: struct {
            left:       s64;
            op:         s64;
            right:      s64;
        }
    }
};
// TO-DO: return the index under which the failure happened, and then, after that index, make the text color red
// to indicate a parsing failure.
Parse_Result :: enum { OK; TOO_MANY_PERIODS; EXPECTED_A_NUMBER; EXPECTED_A_OPERATOR; EXPECTED_A_CLOSING_PARENTHESIS; };
peek_number :: (expression: string, cursor: s64) -> float64, index_increment: s64, result: Parse_Result {
    index_increment := 0;
    while cursor + index_increment < expression.count && expression[cursor + index_increment] == #char " " {
        index_increment += 1;
    }
    number_start := cursor + index_increment;
    if number_start < expression.count && expression[number_start] == #char "-" then index_increment += 1;
    if cursor + index_increment < expression.count && is_digit(expression[cursor + index_increment]) {
        found_period := false;
        // Then, we find the end of this "number"
        while cursor + index_increment <= expression.count - 1 {
            char := expression[cursor + index_increment];
            if char == #char "." {
                if found_period then return 0, index_increment, Parse_Result.TOO_MANY_PERIODS;
                found_period = true;
            }
            if !is_digit(char) && char != #char "." {
                break;
            }
            index_increment += 1;
        }

        number: string = ---;
        number.data    = expression.data + number_start;
        number.count   = cursor + index_increment - number_start;
        // TO-DO: ponder if we should handle the failure of this or not. I don't think this can ever fail, given what we've already assured to this point
        return string_to_float64(number), index_increment, .OK;
    } else {
        // If the character at this point is not a digit, it means we reached the end of the expression
        // and could not find the number we expected. That indicates an improper expression was typed out
        return 0, index_increment, Parse_Result.EXPECTED_A_NUMBER;
    }
}
peek_opeartor :: (expression: string, cursor: s64) -> Operator, index_increment: s64, result: Parse_Result {
    index_increment := 0;
    while cursor + index_increment < expression.count && expression[cursor + index_increment] == #char " " {
        index_increment += 1;
    }
    if cursor + index_increment >= expression.count return .NONE, index_increment, Parse_Result.EXPECTED_A_OPERATOR;
    op_character := expression[cursor + index_increment];
    if is_operator(op_character) {
        op: Operator;
        if op_character == {
            case "+"; op = .ADD;
            case "-"; op = .SUBTRACT;
            case "x"; #through;
            case "*"; op = .MULTIPLY;
            case "/"; op = .DIVIDE;
            case "^"; op = .EXPONENTIATE;
        }
        index_increment += 1;
        return op, index_increment, Parse_Result.OK;
    } else {
        return .NONE, index_increment, Parse_Result.EXPECTED_A_OPERATOR;
    }
}
Parser :: struct {
    cursor:     s64;
    expression: string;
    nodes:      *[..]Expression_Node;
};
parse_number :: (using parser: *Parser) -> s64, result: Parse_Result {
    number, increment, result := peek_number(expression, cursor);
    node                      : Expression_Node;
    if result == .OK {
        cursor      = cursor + increment;
        node.kind   = .NUMBER;
        node.number = number;
    }
    array_add(nodes, node);
    return nodes.count - 1, result;
}
parse_operator :: (using parser: *Parser) -> s64, result: Parse_Result {
    op, increment, result := peek_opeartor(expression, cursor);
    node                  : Expression_Node;
    if result == .OK {
        cursor    = cursor + increment;
        node.kind = .OPEARTOR;
        node.op   = op;
    }
    array_add(nodes, node);
    return nodes.count - 1, result;
}
parse_operand :: (using parser: *Parser) -> index: s64, Parse_Result {
    while cursor < expression.count && expression[cursor] == #char " " {
        cursor += 1;
    }
    if cursor < expression.count && expression[cursor] == #char "(" {
        cursor += 1;
        // Precedence starts over inside the parenthesis: whatever operator our caller is in the
        // middle of can't reach in here, so the inner expression takes everything up to the ")"
        inner, result := parse_expression(parser, 0);
        if result == .OK {
            while cursor < expression.count && expression[cursor] == #char " " {
                cursor += 1;
            }
            if cursor < expression.count && expression[cursor] == #char ")" {
                cursor += 1;
                // No node for the parenthesis themselves, the index of what was inside is the operand
                return inner, .OK;
            } else {
                return inner, .EXPECTED_A_CLOSING_PARENTHESIS;
            }
        } else {
            return inner, result;
        }
    }
    index, result := parse_number(parser);
    return index, result;
}
/*
    This produces a tree for the entire expression in such a way that the binaries that are added onto the array
    in the order in which they must be evaluated. This makes precedence work without much work and makes this quite
    simple.

    Examples:
    1 + 2 * 3 - 4 -> [0] NUMBER   1
                     [1] OPERATOR +
                     [2] NUMBER   2
                     [3] OPERATOR *
                     [4] NUMBER   3
                     [5] BINARY   left=2 op=3 right=4
                     [6] BINARY   left=0 op=1 right=5
                     [7] OPERATOR -
                     [8] NUMBER   4
                     [9] BINARY   left=6 op=7 right=8   <- root

    1 - 2 - 3     -> [0] NUMBER   1
                     [1] OPERATOR -
                     [2] NUMBER   2
                     [3] BINARY   left=0 op=1 right=2
                     [4] OPERATOR -
                     [5] NUMBER   3
                     [6] BINARY   left=3 op=4 right=5

    1 + 2 * 3     -> [0] NUMBER   1
                     [1] OPERATOR +
                     [2] NUMBER   2
                     [3] OPERATOR *
                     [4] NUMBER   3
                     [5] BINARY   left=2 op=3 right=4
                     [6] BINARY   left=0 op=1 right=5
*/
parse_expression :: (using parser: *Parser, min_precedence := 0) -> index: s64, Parse_Result {
    result: Parse_Result;
    left:   s64          = -1;
    op:     s64          = -1;
    right:  s64          = -1;
    while parser.cursor < expression.count {
        if left == -1 {
            left, result = parse_operand(parser);
            if result != .OK || cursor >= expression.count then break;
        }

        assert(op == -1);
        peeked_op, _, peeked_result := peek_opeartor(expression, cursor);
        // This is the point of decision of whether this left number should be use in this new binary, or if it should be yielded to the caller.
        //
        // We determine if we want to keep it here if the caller's precedence (`min_precedence`) is smaller or equal to ours. In that case we
        // create a new binary with it and instead yield the binary's index to be used as the `right` of the caller's express
        if peeked_result == .OK && OPERATOR_PRECEDENCE[peeked_op] > min_precedence {
            op, result = parse_operator(parser);
            if result != .OK || cursor >= expression.count then break;

            assert(right == -1);
            precedence := OPERATOR_PRECEDENCE[peeked_op];
            if peeked_op == .EXPONENTIATE {
                // This makes the exponentiation be right associative as it should e.g. 2^3^2 = 2^(3^2)
                precedence -= 1;
            }
            // When we call this function we want to understand if the next number should be used here, or by another binary.
            // If it's used by another binary, the right here becomes the index to that binary.
            //
            // Read above to understand how this is determined.
            right, result = parse_expression(parser, precedence);
            if result != .OK then break;

            node: Expression_Node;
            node.kind         = .BINARY;
            node.binary.left  = left;
            node.binary.op    = op;
            node.binary.right = right;
            array_add(nodes, node);

            left  = nodes.count - 1;
            op    = -1;
            right = -1;
        } else {
            break;
        }
    }
    return left, result;
}
// Heavily inspired by the conversation between Jonathan Blow and Casey Muratori here https://youtu.be/fIPO4G42wYE?si=elPLn4XFm9FhO-ZS
parse_expression :: (expression: string, nodes: *[..]Expression_Node) -> Parse_Result {
    parser: Parser;
    parser.expression = expression;
    parser.nodes      = nodes;
    parser.cursor     = 0;

    root, result := parse_expression(*parser, 0);
    if result == .OK {
        while parser.cursor < expression.count && expression[parser.cursor] == #char " " {
            parser.cursor += 1;
        }
        if parser.cursor < expression.count then result = .EXPECTED_A_OPERATOR;
    }
    return result;
}
evaluate :: (nodes: [..]Expression_Node) -> float64, success: bool {
    if nodes.count == 0 then return 0, false;
    evaluate_node :: (nodes: [..]Expression_Node, node: Expression_Node) -> float64, success: bool {
        if #complete node.kind == {
            case .BINARY;
                left, right: float64;
                success: bool;

                left, success = evaluate_node(nodes, nodes[node.binary.left]);
                if !success then return 0, false;
                right, success = evaluate_node(nodes, nodes[node.binary.right]);
                if !success then return 0, false;
                if #complete nodes[node.binary.op].op == {
                    case .ADD;
                        return left + right, true;
                    case .SUBTRACT;
                        return left - right, true;
                    case .MULTIPLY;
                        return left * right, true;
                    case .DIVIDE;
                        return left / right, true;
                    case .EXPONENTIATE;
                        return Math.pow(left, right), true;
                    case .NONE;
                        return 0, false;
                }
            case .NUMBER;
                return node.number, true;
            case .OPEARTOR;
                return 0, false;
        }
    }
    // The last binary, that we then use to recurse outward
    outer_binary_or_first_number: Expression_Node;
    found_binary_or_first_number: bool;
    for <nodes {
        if it.kind == .BINARY {
            outer_binary_or_first_number = it;
            found_binary_or_first_number = true;
            break;
        }
    }
    if !found_binary_or_first_number {
        // Assumed that this number is going to be fast to find
        for nodes {
            if it.kind == .NUMBER {
                outer_binary_or_first_number = it;
                found_binary_or_first_number = true;
                break;
            }
        }
    }
    if !found_binary_or_first_number {
        return 0, false;
    }
    evaluation, success := evaluate_node(nodes, outer_binary_or_first_number);
    return evaluation, success;
}

isnan       :: Math.isnan;
FLOAT64_NAN :: Math.FLOAT64_NAN;
U64_MAX     :: Math.U64_MAX;

//
// ===== program styles =====
//
#add_context inter: Font;
// The interface is designed for `MIN_WIDTH` x `MIN_HEIGHT`. On bigger windows, everything gets multiplied by how much
// the window grew on the axis it grew the least, and the buttons stretch to take what's left on the other axis.
#add_context ui_scale: float = 1.0;
scaled :: (value: float) -> float {
    return value * context.ui_scale;
}
MIN_WIDTH    :: 225;
MIN_HEIGHT   :: 445;
DIGITS_SIZE  :: 32;
BUTTON_GAP   :: 8.0;

Palette :: struct {
    text:                 Vector4;
    background:           Vector4;
    background_secondary: Vector4;
    background_tertiary:  Vector4;
    background_hover:     Vector4;
    backgruond_pressed:   Vector4;
    function:             Vector4;
    function_hover:       Vector4;
    function_pressed:     Vector4;
    op:                   Vector4;
    op_text:              Vector4;
    op_hover:             Vector4;
    op_pressed:           Vector4;
    error:                Vector4;
}
DARK_PALETTE :: Palette.{
    text                 = #run hex("#ECECEC"),
    background           = #run hex("#0F0F10"),
    background_secondary = #run hex("#19191B"),
    background_tertiary  = #run hex("#262628"),
    background_hover     = #run hex("#313134"),
    backgruond_pressed   = #run hex("#1E1E20"),
    function             = #run hex("#3A3A3D"),
    function_hover       = #run hex("#464649"),
    function_pressed     = #run hex("#2E2E30"),
    op                   = #run hex("#ECECEC"),
    op_text              = #run hex("#19191B"),
    op_hover             = #run hex("#FFFFFF"),
    op_pressed           = #run hex("#CFCFD2"),
    error                = #run hex("#E85B5B"),
};
LIGHT_PALETTE :: Palette.{
    text                 = #run hex("#19191B"),
    background           = #run hex("#FFFFFF"),
    background_secondary = #run hex("#F2F2F4"),
    background_tertiary  = #run hex("#E4E4E7"),
    background_hover     = #run hex("#D9D9DD"),
    backgruond_pressed   = #run hex("#EDEDEF"),
    function             = #run hex("#D1D1D6"),
    function_hover       = #run hex("#C5C5CB"),
    function_pressed     = #run hex("#DCDCE0"),
    op                   = #run hex("#19191B"),
    op_text              = #run hex("#F2F2F4"),
    op_hover             = #run hex("#000000"),
    op_pressed           = #run hex("#3A3A3D"),
    error                = #run hex("#D64545"),
};
palette := DARK_PALETTE;

Button_Kind :: enum {
    DIGIT;
    // The ones that are neither a digit nor an operator, like the parenthesis
    FUNCTION;
    OPERATOR;
}
Button :: (style: Style, contents: string, is_pressed := false, kind := Button_Kind.DIGIT) -> clicked: bool {
    background, hover, pressed: Vector4;
    if #complete kind == {
        case .DIGIT;    background, hover, pressed = palette.background_tertiary, palette.background_hover, palette.backgruond_pressed;
        case .FUNCTION; background, hover, pressed = palette.function, palette.function_hover, palette.function_pressed;
        case .OPERATOR; background, hover, pressed = palette.op, palette.op_hover, palette.op_pressed;
    }

    clicked := false;
    element(overwrite(Style.{
        border_radius   = scaled(6.0),
        background      = color(background),
        color           = ifx kind == .OPERATOR then palette.op_text else VECTOR4_NAN,
        font_size       = scaled(24),
        x_justification = .CENTER,
        y_justification = .CENTER,
        width           = grow(),
        height          = grow(),
    }, style), #code {
        button := get_node();
        if is_mouse_inside() {
            button.style.background = color(hover);
        }
        clicked = on_click();
        if (is_mouse_held() && is_mouse_inside()) || is_pressed {
            button.style.background = color(pressed);
        }
        text(contents);
    });
    return clicked;
}

// Since we're not really using any complicated UTF8, but rather only ASCII input as there are only numbers
// and operators, we can simply remove by index as all characters are only going to be one byte.
is_expression_character :: (input: u8) -> bool {
    return is_digit(input) || is_operator(input) || is_any(input, " .()");
}

reverse_number_sign :: (using input_state: *Input_State) -> changed: bool {
    start := value.count;
    while start > 0 && (is_digit(value[start - 1]) || value[start - 1] == #char ".") {
        start -= 1;
    }
    changed := start < value.count;
    if changed {
        before_minus := start - 2;
        while before_minus >= 0 && value[before_minus] == #char " " {
            before_minus -= 1;
        }
        is_sign :=
               start > 0
            && value[start - 1] == #char "-"
            && (before_minus < 0 || !(is_digit(value[before_minus]) || is_any(value[before_minus], ".)")));
        if is_sign then delete_from_input(input_state, start - 1, start);
        else            insert_into_input(input_state, "-", start, start);
    }
    return changed;
}
// Removes what was last added by one of the buttons. The operator buttons surround the operator with spaces, so
// those go away together with the operator.
remove_last :: (using input_state: *Input_State) {
    start := value.count;
    while start > 0 && value[start - 1] == #char " " {
        start -= 1;
    }
    if start > 0 {
        start -= 1;
        if is_operator(value[start]) {
            while start > 0 && value[start - 1] == #char " " {
                start -= 1;
            }
        }
    }
    delete_from_input(input_state, start, value.count);
}

App :: () {
    window   := context.forbear.window;
    viewport := get_viewport_size();
    // The lower bound keeps font sizes sane on a degenerate viewport, like the one of a minimized window
    context.ui_scale    = max(min(viewport.x / MIN_WIDTH, viewport.y / MIN_HEIGHT), 0.5);

    evaluation_success := state(false);
    result             := state(float64);

    input_state        := scope(use_input_state());

    element(Style.{
        direction  = .VERTICAL,
        background = color(palette.background_secondary),
        width      = fixed(viewport.x),
        height     = fixed(viewport.y),
    }, #code {
        element(Style.{ direction = .VERTICAL }, #code {
            scope(Input(Style.{
                background      = color(palette.background),
                border_width    = all(0),
                border_radius   = 0,
                padding         = in_line(bottom(top(scaled(10)), scaled(30)), scaled(5)),
                y_justification = .CENTER,
                font_size       = scaled(DIGITS_SIZE),
                width           = fixed(viewport.x),
            }, input_state, input_character_filter = is_expression_character));

            nodes: [..]Expression_Node;
            evaluation_success.* = parse_expression(to_string(input_state.value.data, input_state.value.count), *nodes) == .OK;
            if evaluation_success.* {
                evaluation, success := evaluate(nodes);
                result.*             = evaluation;
                evaluation_success.* = success;
            }

            if evaluation_success.* {
                element(Style.{
                    background = color(palette.background),
                    padding    = all(scaled(5.0)),
                    font_size  = scaled(12),
                    placement  = relative(Vector2.{ scaled(5.0), scaled(10.0) }, .BOTTOM_RIGHT),
                }, #code {
                    text(sprint("= %", result.*));
                });
            }
        });

        Row :: (body: Code, location := #caller_location) #expand {
            element(Style.{width = grow(), height = grow()}, body, location);
        }
        column_style :: (span := 1.0) -> Style {
            return Style.{width = grow(span), height = grow(), margin = all(scaled(BUTTON_GAP / 2))};
        }
        element(Style.{
            direction       = .VERTICAL,
            // The other half, so that the buttons are also a full gap away from the edges
            padding         = all(scaled(BUTTON_GAP / 2)),
            width           = grow(),
            height          = grow(),
        }, #code {
            using input_state;
            Row(#code {
                if scope(Button(column_style(2.0), "C", kind = .FUNCTION)) {
                    delete_from_input(input_state, 0, value.count);
                    // There's nothing to evaluate anymore, and the result is only updated when the evaluation succeeds
                    result.* = 0;
                }
                if scope(Button(column_style(2.0), "⌫", is_pressed = is_key_held(Key.BACKSPACE), kind = .FUNCTION)) {
                    remove_last(input_state);
                }
            });
            Row(#code {
                if scope(Button(column_style(), "(", is_pressed = is_key_held(Key.PARENTHESIS_LEFT), kind = .FUNCTION)) {
                    insert_into_input(input_state, "(", value.count, value.count);
                }
                if scope(Button(column_style(), ")", is_pressed = is_key_held(Key.PARENTHESIS_RIGHT), kind = .FUNCTION)) {
                    insert_into_input(input_state, ")", value.count, value.count);
                }
                if scope(Button(column_style(), "+/-", kind = .FUNCTION)) {
                    if reverse_number_sign(input_state) {
                        cursor = value.count;
                        scheduled_scroll_to_cursor = true;
                    }
                }
                if scope(Button(column_style(), "^", is_pressed = is_key_held(Key.CARET), kind = .OPERATOR)) {
                    insert_into_input(input_state, " ^ ", value.count, value.count);
                }
            });
            Row(#code {
                if scope(Button(column_style(), "7", is_pressed = is_key_held(Key.DIGIT_7))) {
                    insert_into_input(input_state, "7", value.count, value.count);
                }
                if scope(Button(column_style(), "8", is_pressed = is_key_held(Key.DIGIT_8))) {
                    insert_into_input(input_state, "8", value.count, value.count);
                }
                if scope(Button(column_style(), "9", is_pressed = is_key_held(Key.DIGIT_9))) {
                    insert_into_input(input_state, "9", value.count, value.count);
                }
                if scope(Button(column_style(), "÷", is_pressed = is_key_held(Key.SLASH), kind = .OPERATOR)) {
                    insert_into_input(input_state, " / ", value.count, value.count);
                }
            });
            Row(#code {
                if scope(Button(column_style(), "4", is_pressed = is_key_held(Key.DIGIT_4))) {
                    insert_into_input(input_state, "4", value.count, value.count);
                }
                if scope(Button(column_style(), "5", is_pressed = is_key_held(Key.DIGIT_5))) {
                    insert_into_input(input_state, "5", value.count, value.count);
                }
                if scope(Button(column_style(), "6", is_pressed = is_key_held(Key.DIGIT_6))) {
                    insert_into_input(input_state, "6", value.count, value.count);
                }
                if scope(Button(column_style(), "×",   is_pressed = is_key_held(Key.X)
                                                    || is_key_held(Key.ASTERISK), kind = .OPERATOR)) {
                    insert_into_input(input_state, " * ", value.count, value.count);
                }
            });
            Row(#code {
                if scope(Button(column_style(), "1", is_pressed = is_key_held(Key.DIGIT_1))) {
                    insert_into_input(input_state, "1", value.count, value.count);
                }
                if scope(Button(column_style(), "2", is_pressed = is_key_held(Key.DIGIT_2))) {
                    insert_into_input(input_state, "2", value.count, value.count);
                }
                if scope(Button(column_style(), "3", is_pressed = is_key_held(Key.DIGIT_3))) {
                    insert_into_input(input_state, "3", value.count, value.count);
                }
                if scope(Button(column_style(), "+", is_pressed = is_key_held(Key.PLUS), kind = .OPERATOR)) {
                    insert_into_input(input_state, " + ", value.count, value.count);
                }
            });
            Row(#code {
                Row(#code {
                    if scope(Button(column_style(), "0", is_pressed = is_key_held(Key.DIGIT_0))) {
                        insert_into_input(input_state, "0", value.count, value.count);
                    }
                });
                Row(#code {
                    if scope(Button(column_style(), ".", is_pressed = is_key_held(Key.PERIOD))) {
                        insert_into_input(input_state, ".", value.count, value.count);
                    }
                    if scope(Button(column_style(), "-", is_pressed = is_key_held(Key.MINUS), kind = .OPERATOR)) {
                        insert_into_input(input_state, " - ", value.count, value.count);
                    }
                });
            });
        });

        if on_key_down(.ENTER) {
            stringified_result := tprint("%", result.*);
            insert_into_input(input_state, stringified_result, 0, input_state.value.count, is_expression_character);
            input_state.cursor                     = 0;
            input_state.scheduled_scroll_to_cursor = true;

            copy_to_clipboard(stringified_result);
        }
    });
}

render :: (data: *void) {
    push_frame_allocator();
    defer prepare_for_next_frame();
    palette = ifx context.forbear.window.theme == .DARK then DARK_PALETTE else LIGHT_PALETTE;
    context.forbear.base_style.color = palette.text;
    scope(App());

    layout();
    draw(palette.background_secondary);

    reset_temporary_storage();

    memory_visualizer_per_frame_update();
}

main :: () {
    backend: Backend;
    window: Window;
    init_backend(*backend);
    init_window(*backend,
                *window,
                MIN_WIDTH,
                MIN_HEIGHT,
                "Calculator",
                min_width = MIN_WIDTH,
                min_height = MIN_HEIGHT);

    context.inter = #run create_font(read_entire_file(tprint("%Inter.ttf", #filepath)));

    forbear: Forbear;
    frame_arena: Frame_Arena;
    init_forbear(*forbear, *frame_arena, *backend, *window, Base_Style.{
        font           = *context.inter,
        color          = palette.text,
        font_size      = 16,
        language       = .ENGLISH,
        text_direction = .LEFT_TO_RIGHT
    });

    init_font(*context.inter);

    #if OS == .WINDOWS || OS == .MACOS {
        backend.render = render;
    }

    while window.running {
        push_frame_allocator();

        #if OS == .LINUX {
            while true {
                event := next_event(*backend.connection, !can_draw(window));
                if !event.something {
                    break;
                }
                update_backend(*backend, event);
                update_window(*backend, *window, event);
            }
        } else #if OS == .MACOS {
            update_backend(*backend);
            update_window(*backend, *window);
        } else #if OS == .WINDOWS {
            update_backend(*backend);
        }

        render(null);
    }
}
