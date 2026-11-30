// TODO: Refactor this based on render settings update after water physics
LEFT_BOUND_PCT: float32: 0.30;
RIGHT_BOUND_PCT: float32: 0.78125;
LEFT_CHANNEL_MID_PCT: float32: #run LEFT_BOUND_PCT / 2;
RIGHT_CHANNEL_MID_PCT: float32: #run RIGHT_BOUND_PCT + (LEFT_BOUND_PCT / 2);

Map_Screen_State :: struct {
    selected_idx: int;
    cursor_position: Coord;
    cursor_rotation: u8;
    available_rooms: [..]u32;
    cursor_state: Map_Cursor_State;

    // UI Values
    grid_top: float;
    grid_bot: float;
    grid_left: float;
    grid_right: float;
    grid_length: float;
    tile_length: float;
}

Map_Cursor_State :: enum {
    SELECT;
    PLACE;
}

Map_Direction :: enum {
    EAST;
    SOUTH;
    WEST;
    NORTH;
}

#add_context room_table: *Table(u32, Room);
#add_context map: *Map;
#add_context map_screen_state: *Map_Screen_State;
#add_context world: *World;

init_map_screen :: () {
    if !context.room_table {
        context.room_table = New(Table(u32, Room));
    }

    if !context.map_screen_state {
        context.map_screen_state = New(Map_Screen_State);
    }

    if !context.map {
        context.map = New(Map);
    }

    rooms_refresh();
    map_refresh();
    update_map_screen_ui_values();
}

update_map_screen_ui_values :: () {
    line_type := Screen_Kind.MAP;
    mss := context.map_screen_state;
    mss.grid_top = get_screen_line(0.88, .Y, line_type);
    mss.grid_bot = get_screen_line(0.025, .Y, line_type);
    mss.grid_length = mss.grid_top - mss.grid_bot;
    mss.tile_length = (mss.grid_length) / 10;
    center_x := get_screen_line(0.75, .X, line_type);
    mss.grid_left = center_x - (mss.grid_length * 0.5);
    mss.grid_right = center_x + (mss.grid_length * 0.5);

    using mss;
    print("Left: %\nRight: %\n Top: %\n Bot: %\n", grid_left, grid_right, grid_top, grid_bot);
}

render_map_grid :: () {
    set_shader_for_color(true);
    using context.map_screen_state;

    for 0..MAP_HEIGHT {
        x := (xx it * tile_length) + grid_left;
        y := (xx it * tile_length) + grid_bot;

        immediate_quad(
                       .{grid_left, y + 1.5},
                       .{grid_left, y - 1.5},
                       .{grid_right, y - 1.5},
                       .{grid_right, y + 1.5},
                       .{0, 0, 0, 1});

        immediate_quad(
                       .{x - 1.5, grid_top},
                       .{x - 1.5, grid_bot},
                       .{x + 1.5, grid_bot},
                       .{x + 1.5, grid_top},
                       .{0, 0, 0, 1});
    }
}

render_map_cursor :: () {
    using context.map_screen_state;

    selected_coord_idx := coord_to_index(cursor_position, .MAP);

    left := grid_left + (xx cursor_position.x * tile_length);
    right := left + tile_length;
    bot := grid_bot + (xx cursor_position.y * tile_length);
    top := bot + tile_length;

    display_cursor := context.map.occupied[selected_coord_idx] || available_rooms.count <= 0;

    if display_cursor {
        set_shader_for_images(*context.atlas.industrial_atlas.texture);
        uv_quad := uv_quad_from_atlas(*context.atlas.industrial_atlas, 41);

        immediate_quad(
                       .{left, top},
                       .{left, bot},
                       .{right, bot},
                       .{right, top},
                       .{1, 1, 1, 1},
                       uv_quad[0],
                       uv_quad[1],
                       uv_quad[2],
                       uv_quad[3]);
    } else {
        room_to_display := get_room_at_wrapping_index(selected_idx);
        if room_to_display {
            set_shader_for_images(*room_to_display.texture);
            rot := cast(float)cursor_rotation * (PI / 2);
            p: [4]Vector2;
            p[0] = .{left, bot};
            p[1] = .{right, bot};
            p[2] = .{right, top};
            p[3] = .{left, top};

            pos := Vector2.{(left + right) / 2, (top + bot) / 2};

            for 0..3 {
                p[it] -= pos;
                p[it] = rotate(p[it], rot);
                p[it] += pos;
            }
            immediate_quad(
                           p[0],
                           p[1],
                           p[2],
                           p[3],
                           .{1, 1, 1, 1});
        }
    }
}

render_map_placement_scene :: () {
    set_render_target(*context.render_settings.map_screen_texture);
    GL.glTexParameteri(GL.GL_TEXTURE_2D, GL.GL_TEXTURE_MIN_FILTER, GL.GL_NEAREST);
    GL.glTexParameteri(GL.GL_TEXTURE_2D, GL.GL_TEXTURE_MAG_FILTER, GL.GL_NEAREST);
    clear_render_target(0.3, 0.1, 0.5, 1);
    render_map_grid();
    render_map_placed_room_cards();
    render_map_cursor();
    // render_selected_room();
    render_map_selected_room();
    render_map_placement_ui();
    render_map_screen_controls();

    set_render_target(context.render_settings.window);
    set_shader_for_images(*context.render_settings.map_screen_texture);

    rs := context.render_settings;

    center_x := (cast(float)rs.physical.width / 2.0);
    half_x := (cast(float)rs.digital.width / 2.0);
    left := center_x - half_x;
    right := center_x + half_x;

    center_y := (cast(float)rs.physical.height / 2.0);
    half_y := (cast(float)rs.digital.height / 2.0);
    top := center_y - half_y;
    bot := center_y + half_y;

    sv: [4]Vector2;
    sv[0] = .{left, top};
    sv[1] = .{right, top};
    sv[2] = .{right, bot};
    sv[3] = .{left, bot};

    immediate_quad(sv[0], sv[1], sv[2], sv[3], .{1, 1, 1, 1});
}

render_map_placed_room_cards :: () {
    using context.map_screen_state;
    for context.map.placed_room_cards {
        room_to_display := get_room_from_hash(it.room_hash);

        if room_to_display {
            left := grid_left + (xx it.coord.x * tile_length);
            right := left + tile_length;
            bot := grid_bot + (xx it.coord.y * tile_length);
            top := bot + tile_length;
            rot := cast(float32)it.rotation * (PI / 2);
            pos := Vector2.{(left + right) / 2, (top + bot) / 2};

            set_shader_for_images(*room_to_display.texture);

            p: [4]Vector2;
            p[0] = .{left, bot};
            p[1] = .{right, bot};
            p[2] = .{right, top};
            p[3] = .{left, top};

            for 0..3 {
                p[it] -= pos;
                p[it] = rotate(p[it], rot);
                p[it] += pos;
            }
            immediate_quad(
                           p[0],
                           p[1],
                           p[2],
                           p[3],
                           .{1, 1, 1, 1});
        }

        // left, right, bot, top := render_boundaries_from_cell(it.coord);
        // rot := cast(float32)it.rotation * (PI / 2);
        // pos := Vector2.{(left + right) / 2, (top + bot) / 2};
        // size := Vector2.{right - left, top - bot};
        // render_sprite(*room_sprite, pos, size, rotation = rot, color = .{1, 1, 1, 1});
    }
}

rooms_refresh :: () {
    if context.room_table.count > 0 {
        table_reset(context.room_table);
    }
    load_all_rooms();
}

map_refresh :: () {
    if context.map_screen_state.available_rooms.count > 0 {
        array_reset_keeping_memory(*context.map_screen_state.available_rooms);
    }
    if context.map.placed_room_cards.count > 0 {
        array_reset_keeping_memory(*context.map.placed_room_cards);
    }
    memset(*context.map.occupied, 0, MAP_WIDTH * MAP_HEIGHT);

    for context.room_table {
        if it.flags & .STATIC == 0 {
            // array_add(*context.map_screen_state.available_rooms, it_index);
        } else {
            room_card: Room_Card;
            room_card.room_hash = it_index;
            room_card.coord = it.static_position;
            room_card.rotation = 0;
            array_add(*context.map.placed_room_cards, room_card);
            context.map.occupied[coord_to_index(room_card.coord, .MAP)] = true;
        }
    }
}

init_world :: () {
    if !context.world {
        context.world = New(World);
    }
    reset_world_tilemap();
}

rotate_room :: (r: Room) -> Room {
    out: Room;
    for x: 0..ROOM_WIDTH - 1 {
        for y: 0..ROOM_HEIGHT - 1 {
            new_index := coord_to_index(.{xx (ROOM_WIDTH - y - 1), xx x});
            old_index := coord_to_index(.{xx x, xx y});
            out.int_grid[new_index] = rotate_collision_tile(r.int_grid[old_index]);
        }
    }
    // Need to rotate_entities here
    out.rune = rotate_rune(r.rune, 1);
    out.exits = rotate_room_exits(r.exits, 1);
    return out;
}

rotate_collision_tile :: (t: Collision_Tile) -> Collision_Tile {
    tile := t;
    if t == {
    case .TOP_HALF;
        tile = .LEFT_HALF;
    case .LEFT_HALF;
        tile = .BOT_HALF;
    case .BOT_HALF;
        tile = .RIGHT_HALF;
    case .RIGHT_HALF;
        tile = .TOP_HALF;
    }
    return tile;
}

rotate_room_exits :: (exits: Room_Exits, rot: int = 0) -> Room_Exits {
    // macro to write *slightly* less code
    _has_exit :: (exit: Room_Exits) -> bool #expand {
        return `n & exit == exit;
    }

    if rot == 0 then return exits;
    n := exits;
    for 1..rot {
        ir: Room_Exits;
        // North
        if _has_exit(.NORTH_EAST) then ir |= .WEST_NORTH;
        if _has_exit(.NORTH) then ir |= .WEST;
        if _has_exit(.NORTH_WEST) then ir |= .WEST_SOUTH;
        // West
        if _has_exit(.WEST_NORTH) then ir |= .SOUTH_WEST;
        if _has_exit(.WEST) then ir |= .SOUTH;
        if _has_exit(.WEST_SOUTH) then ir |= .SOUTH_EAST;
        // South
        if _has_exit(.SOUTH_EAST) then ir |= .EAST_NORTH;
        if _has_exit(.SOUTH) then ir |= .EAST;
        if _has_exit(.SOUTH_WEST) then ir |= .EAST_SOUTH;
        // East
        if _has_exit(.EAST_SOUTH) then ir |= .NORTH_EAST;
        if _has_exit(.EAST) then ir |= .NORTH;
        if _has_exit(.EAST_NORTH) then ir |= .NORTH_WEST;
        n = ir;
    }
    return n;
}

rotate_coord :: (c: Coord, kind: Coord_Kind = .ROOM) -> Coord #expand {
    width: int;
    if kind == {
    case .ROOM;
        width = ROOM_WIDTH;
    case .MAP;
        width = MAP_WIDTH;
    case .WORLD;
        width = WORLD_WIDTH;
    }
    return .{xx width - c.y - 1, c.x};
}

// Map Placement and editing
get_room_at_wrapping_index :: (req_idx: int) -> *Room {
    idx := ifx req_idx == 0 then 0 else req_idx % context.map_screen_state.available_rooms.count;
    return table_find_pointer(context.room_table, context.map_screen_state.available_rooms[idx]);
}

next_map_selected_idx :: () {
    new_idx := context.map_screen_state.selected_idx + 1;
    if new_idx >= context.map_screen_state.available_rooms.count then new_idx = 0;
    context.map_screen_state.selected_idx = new_idx;
}

prev_map_selected_idx :: () {
    new_idx := context.map_screen_state.selected_idx - 1;
    if new_idx < 0 then new_idx = context.map_screen_state.available_rooms.count - 1;
    context.map_screen_state.selected_idx = new_idx;
}

rotate_map_selected_room :: () {
    new_rot := context.map_screen_state.cursor_rotation + 1;
    if new_rot > 3 then new_rot = 0;
    context.map_screen_state.cursor_rotation = new_rot;
}

map_tile_occupied :: (c: Coord) -> bool #expand {
    return context.map.occupied[coord_to_index(c, .MAP)];
}

get_room_card_under_cursor :: () -> *Room_Card, bool {
    coord := context.map_screen_state.cursor_position;

    for *context.map.placed_room_cards {
        if it.coord == coord return it, true;
    }
    return null, false;
}

render_map_selected_room :: () {
    using context.map_screen_state;

    display_preview: bool;
    hovering_over_placed_room := map_tile_occupied(cursor_position);
    has_room_selected := available_rooms.count > 0;

    if hovering_over_placed_room || has_room_selected {
        display_preview = true;
    }

    if display_preview {
        room_to_display: *Room;
        rotation: float;
        if hovering_over_placed_room {
            for context.map.placed_room_cards {
                if cursor_position == it.coord {
                    room := get_room_from_hash(it.room_hash);
                    if room {
                        room_to_display = room;
                        rotation = cast(float)it.rotation * (PI / 2);
                    }
                }
            }
        } else if has_room_selected {
            // print("There are selectable rooms\n");
            room := get_room_at_wrapping_index(selected_idx);
            if room {
                room_to_display = room;
                rotation = cast(float)cursor_rotation * (PI / 2);
            }
        }

        if room_to_display {
            set_shader_for_images(*room_to_display.texture);
            line_type := Screen_Kind.MAP;
            left := get_screen_line(0.0125, .X, line_type);
            right := get_screen_line(0.4, .X, line_type);
            bot := get_screen_line(0.0125, .Y, line_type);
            top := bot + (right - left);

            p: [4]Vector2;
            p[0] = .{left, bot};
            p[1] = .{right, bot};
            p[2] = .{right, top};
            p[3] = .{left, top};

            pos := Vector2.{(left + right) / 2, (top + bot) / 2};

            for 0..3 {
                p[it] -= pos;
                p[it] = rotate(p[it], rotation);
                p[it] += pos;
            }
            immediate_quad(
                           p[0],
                           p[1],
                           p[2],
                           p[3],
                           .{1, 1, 1, 1});
        }
    }

    // should_render: bool;
    // sprite: Sprite;
    // rotation: float;
    // 
    // if context.map_screen_state.cursor_state == {
    // case .PLACE;
    //     room := get_room_at_wrapping_index(context.map_screen_state.selected_idx);
    //     rotation = cast(float32)context.map_screen_state.cursor_rotation * (PI / 2);
    //     if room {
    //         sprite = make_sprite(*room.texture);
    //         should_render = true;
    //     }
    // case .SELECT;
    //     card, ok := get_room_card_under_cursor();
    //     if ok {
    //         room := table_find_pointer(context.room_table, card.room_hash);
    //         rotation = cast(float32)card.rotation * (PI / 2);
    //         if room {
    //             sprite = make_sprite(*room.texture);
    //             should_render = true;
    //         }
    //     }
    // }
    // 
    // if should_render {
    //     position := Vector2.{325, 350};
    //     size := Vector2.{580, 580};
    //     render_sprite(*sprite, position, size, rotation = rotation);
    // }
}

render_selected_room :: () {
    should_render: bool;
    sprite: Sprite;
    rotation: float;

    if context.map_screen_state.cursor_state == {
    case .PLACE;
        room := get_room_at_wrapping_index(context.map_screen_state.selected_idx);
        rotation = cast(float32)context.map_screen_state.cursor_rotation * (PI / 2);
        if room {
            sprite = make_sprite(*room.texture);
            should_render = true;
        }
    case .SELECT;
        card, ok := get_room_card_under_cursor();
        if ok {
            room := table_find_pointer(context.room_table, card.room_hash);
            rotation = cast(float32)card.rotation * (PI / 2);
            if room {
                sprite = make_sprite(*room.texture);
                should_render = true;
            }
        }
    }

    if should_render {
        position := Vector2.{325, 350};
        size := Vector2.{580, 580};
        render_sprite(*sprite, position, size, rotation = rotation);
    }
}

place_or_select_room_at_position :: () {
    coord_idx := coord_to_index(context.map_screen_state.cursor_position, .MAP);
    if context.map_screen_state.cursor_state == {
    case .PLACE;
        avail_idx := context.map_screen_state.selected_idx;

        if context.map.occupied[coord_idx] {
            print("TRIED TO PLACE MAP IN OCCUPIED SPACE BECAUSE IM INCONSIDERATE\n");
            // play sound and trigger some juice
        } else {
            context.map.occupied[coord_idx] = true;
            room_card: Room_Card;
            room_card.room_hash = context.map_screen_state.available_rooms[avail_idx];
            room_card.coord = context.map_screen_state.cursor_position;
            room_card.rotation = context.map_screen_state.cursor_rotation;

            array_add(*context.map.placed_room_cards, room_card);
            array_ordered_remove_by_index(*context.map_screen_state.available_rooms, avail_idx);

            if context.map_screen_state.available_rooms.count > 0 {
                next_map_selected_idx();
            } else {
                context.map_screen_state.cursor_state = .SELECT;
            }
        }
    case .SELECT;
        if context.map.occupied[coord_idx] {
            pos := context.map_screen_state.cursor_position;
            idx_of_room: int;
            for context.map.placed_room_cards {
                if it.coord == pos {
                    idx_of_room = it_index;
                    break;
                }
            }

            placed_card := context.map.placed_room_cards[idx_of_room];
            hash := placed_card.room_hash;
            room_to_grab := table_find_pointer(context.room_table, hash);
            room_is_occupied := placed_card.coord == context.player_data.current_room;
            if !room_to_grab {
                print("Tried to grab a room with an invalid ptr\n");
            }

            if room_to_grab.flags & .STATIC == .STATIC || room_is_occupied {
                if room_is_occupied print("Can't move the room you are currently in\n");
                // Add screen shake and play a sound
            } else {
                context.map_screen_state.cursor_rotation = context.map.placed_room_cards[idx_of_room].rotation;
                context.map.occupied[coord_idx] = false;
                array_unordered_remove_by_index(*context.map.placed_room_cards, idx_of_room);
                array_add(*context.map_screen_state.available_rooms, hash);

                returned_room_idx: int;
                for context.map_screen_state.available_rooms {
                    if it == hash {
                        returned_room_idx = it_index;
                        break;
                    }
                }
                context.map_screen_state.selected_idx = returned_room_idx;
                context.map_screen_state.cursor_state = .PLACE;
            }
        }
    }
}

move_map_cursor :: () {
    if is_action_buffered(.MOVE_LEFT) {
        consume_action(.MOVE_LEFT);
        new_x := context.map_screen_state.cursor_position.x - 1;
        if new_x < 0 {
            new_x = 0;
        }
        context.map_screen_state.cursor_position.x = new_x;
    }

    if is_action_buffered(.MOVE_RIGHT) {
        consume_action(.MOVE_RIGHT);
        new_x := context.map_screen_state.cursor_position.x + 1;
        if new_x > MAP_WIDTH - 1 {
            new_x = MAP_WIDTH - 1;
        }
        context.map_screen_state.cursor_position.x = new_x;
    }

    if is_action_buffered(.MOVE_UP) {
        consume_action(.MOVE_UP);
        new_y := context.map_screen_state.cursor_position.y + 1;
        if new_y > MAP_HEIGHT - 1 {
            new_y = MAP_HEIGHT - 1;
        }
        context.map_screen_state.cursor_position.y = new_y;
    }

    if is_action_buffered(.MOVE_DOWN) {
        consume_action(.MOVE_DOWN);
        new_y := context.map_screen_state.cursor_position.y - 1;
        if new_y < 0 {
            new_y = 0;
        }
        context.map_screen_state.cursor_position.y = new_y;
    }
}

map_screen_update :: () {
    move_map_cursor();
    if is_action_buffered(.MENU_UP) {
        consume_action(.MENU_UP);
        prev_map_selected_idx();
    }

    if is_action_buffered(.MENU_DOWN) {
        consume_action(.MENU_DOWN);
        next_map_selected_idx();
    }

    if is_action_buffered(.MAP_SCREEN_ROTATE) {
        consume_action(.MAP_SCREEN_ROTATE);
        rotate_map_selected_room();
    }

    if is_action_buffered(.CONFIRM) {
        consume_action(.CONFIRM);
        place_or_select_room_at_position();
    }

    if is_action_buffered(.CANCEL) {
        consume_action(.CANCEL);

        if context.map_screen_state.cursor_state == .PLACE {
            context.map_screen_state.cursor_state = .SELECT;
        } else if context.map_screen_state.cursor_state == .SELECT && context.map_screen_state.available_rooms.count > 0 {
            context.map_screen_state.cursor_state = .PLACE;
        }
    }

    if is_action_buffered(.BAKE_MAP) {
        consume_action(.BAKE_MAP);
        bake_world();
    }

    if is_action_buffered(.INTERACT) {
        consume_action(.INTERACT);
        exit_map_placement_screen();
    }
}

render_map_screen_controls :: () {
    screen_x := 15;
    screen_y := (cast(int)get_screen_line(1, .Y, .PHYSICAL)) - 50;
    draw_text(context.atlas.font, screen_x, screen_y, "WASD - MOVE");
    screen_y -= 100;
    if context.map_screen_state.cursor_state == {
    case .SELECT;
        draw_text(context.atlas.font, screen_x, screen_y, "RTRN - PICK_UP");
    case .PLACE;
        draw_text(context.atlas.font, screen_x, screen_y, "RTRN - PLACE");
    }
    screen_y -= 100;
    draw_text(context.atlas.font, screen_x, screen_y, "BCK_SPCE - MODE");
    screen_y -= 100;
    draw_text(context.atlas.font, screen_x, screen_y, "R - ROTATE");
    screen_y -= 100;
    if context.map_screen_state.cursor_state == .PLACE && context.map_screen_state.available_rooms.count > 1 {
        draw_text(context.atlas.font, screen_x, screen_y, "UP/DOWN - SELECT");
    }
}

render_map_placement_ui :: () {
    x: float32 = RIGHT_CHANNEL_MID_PCT * xx context.render_settings.physical.width;
    y: float32 = 950;
    element: int;
    size := Vector2.{300, 300};
    if context.map_screen_state.available_rooms.count > 0 {
        for context.map_screen_state.selected_idx..context.map_screen_state.selected_idx + 6 {
            room := get_room_at_wrapping_index(it);
            if room {
                if it == context.map_screen_state.selected_idx {
                    render_room_and_frame(room, .{x, y}, size);
                } else {
                    sprite := make_sprite(*room.texture);
                    render_sprite(*sprite, .{x, y}, size * 0.4583);
                }
            }
            y -= 220;
        }
    }
}

calculate_map_coord_from_position :: (position: Vector2) -> Coord, bool {
    raw_conversion := Vector2.{position.x / TILE_SIZE, position.y / TILE_SIZE};
    c := Coord.{xx raw_conversion.x, xx raw_conversion.y};
    if c.x == 0 && c.y == 0 return c, false;
    if c.x % (ROOM_WIDTH + COLUMN_WIDTH) == 0 || c.y % (ROOM_HEIGHT + COLUMN_WIDTH) == 0 return c, false;
    c.x = c.x / (ROOM_WIDTH + COLUMN_WIDTH);
    c.y = c.y / (ROOM_HEIGHT + COLUMN_WIDTH);
    return c, true;
}
