DISPLAY_WIDTH :: #run cast(s32)(TILE_SIZE * 40); // 320;
DISPLAY_HEIGHT :: #run cast(s32)((cast(float32)TILE_SIZE * 22.5)); // 180;

Render_Settings :: struct {
    gameplay_texture: Texture;
    map_screen_texture: Texture;
    physical: Display_Info;
    digital: Display_Info;
    map: Display_Info;
    gameplay: Display_Info;
    window: Window_Type;
    should_close: bool;
}

Display_Info :: struct {
    width: s32;
    height: s32;
    clear_color: Vector4;
}

Screen_Axis :: enum {
    X;
    Y;
}

Screen_Kind :: enum {
    PHYSICAL;
    GAMEPLAY;
    DIGITAL;
    MAP;
}

get_screen_line :: (percentage: float, axis: Screen_Axis, kind: Screen_Kind) -> float {
    margin: float;
    rs := context.render_settings;
    if kind == {
    case .PHYSICAL;
        if axis == {
        case .X;
            margin = percentage * (cast(float)rs.physical.width);
        case .Y;
            margin = percentage * (cast(float)rs.physical.height);
        }
    case .DIGITAL;
        if axis == {
        case .X;
            margin = percentage * (cast(float)rs.digital.width);
        case .Y;
            margin = percentage * (cast(float)rs.digital.height);
        }
    case .GAMEPLAY;
        if axis == {
        case .X;
            margin = percentage * (cast(float)rs.gameplay.width);
        case .Y;
            margin = percentage * (cast(float)rs.gameplay.height);
        }
    case .MAP;
        if axis == {
        case .X;
            margin = percentage * (cast(float)rs.map.width);
        case .Y;
            margin = percentage * (cast(float)rs.map.height);
        }
    }
    return margin;
}

#add_context render_settings: *Render_Settings;

init_render_settings :: () {
    if !context.render_settings {
        rs := New(Render_Settings);
        rs.physical = Display_Info.{1920, 1080, .{0, 0, 0, 1}};
        rs.digital = Display_Info.{1920, 1080, .{0, 0, 0, 1}};
        rs.map = Display_Info.{1920, 1080, .{0, 0, 0, 1}};
        rs.gameplay = Display_Info.{cast(s32)(TILE_SIZE * 40), cast(s32)((cast(float32)TILE_SIZE * 22.5)), .{0.2, 0.1, 0.5, 1}};

        rs.window = create_window(rs.physical.width, rs.physical.height, "Room");
        set_render_target(rs.window);
        rs.gameplay_texture = texture_create_render_target(rs.gameplay.width, rs.gameplay.height, xx 4, .No_Skip_Mipmaps);
        rs.map_screen_texture = texture_create_render_target(rs.digital.width, rs.digital.height, xx 4, .No_Skip_Mipmaps);
        context.render_settings = rs;
    }
}

get_tile_ui_data :: (height: int) -> float32, float32, float32, float32, float32, float32 {
    tile_height: float32 = (cast(float32)(context.render_settings.physical.height - 50) / cast(float32)height);
    grid_height: float32 = tile_height * cast(float32)height;
    left_boundary: float32 = (cast(float32)context.render_settings.physical.width - grid_height) / 2;
    right_boundary: float32 = left_boundary + grid_height;
    bot_boundary: float32 = 25.0;
    top_boundary: float32 = bot_boundary + grid_height;

    return tile_height, grid_height, left_boundary, right_boundary, bot_boundary, top_boundary;
}

render :: () {
    // using context.render_settings.physical.clear_color;
    clear_color := ifx context.game_state == .GAMEPLAY then context.render_settings.physical.clear_color else context.render_settings.gameplay.clear_color;
    clear_render_target(clear_color);
    if context.game_state == {
    case .MAP_PLACEMENT;
        render_map_placement_scene();
    case .GAMEPLAY;
        render_gameplay_scene();
    case .ROOM_EDITOR;
        render_room_editor_scene();
    }

    swap_buffers(context.render_settings.window);
}

render_grid :: () {
    grid_lines :: (height: int) #expand {
        tile_height, grid_height, left_boundary, right_boundary, bot_boundary, top_boundary := get_tile_ui_data(height);

        if context.game_state == .MAP_PLACEMENT {
            left_boundary += 200;
            right_boundary += 200;
        }
        line_color: Vector4;
        // if `it == height / 2 {
        if `it == 22 || `it == 23 {
            line_color = .{1, 0, 0, 0.3};
        } else {
            line_color = .{0, 0, 0, 1};
        }
        y_pos: float32 = (xx `it * tile_height) + bot_boundary;
        immediate_quad(
                       .{left_boundary, y_pos + 1.5},
                       .{left_boundary, y_pos - 1.5},
                       .{right_boundary, y_pos - 1.5},
                       .{right_boundary, y_pos + 1.5},
                       line_color);

        x_pos: float32 = (xx `it * tile_height) + left_boundary;
        immediate_quad(
                       .{x_pos - 1.5, top_boundary},
                       .{x_pos - 1.5, bot_boundary},
                       .{x_pos + 1.5, bot_boundary},
                       .{x_pos + 1.5, top_boundary},
                       line_color);
    }

    set_shader_for_color(true);
    if context.game_state == {
    case .ROOM_EDITOR;
        for 0..ROOM_HEIGHT {
            grid_lines(ROOM_HEIGHT);
            draw_current_room_exits(ROOM_HEIGHT);
        }
    case .MAP_PLACEMENT;
        for 0..MAP_HEIGHT {
            grid_lines(MAP_HEIGHT);
        }
    }
}

draw_current_room_exits :: (height: int) {
    _has_exit :: (exit: Room_Exits) -> bool #expand {
        return `room.exits & exit == exit;
    }
    room := context.room_editor_state.current_room;

    tile_height, grid_height, left_boundary, right_boundary, bot_boundary, top_boundary := get_tile_ui_data(height);

    h_west_start: float32 = left_boundary;
    h_west_end: float32 = left_boundary + (tile_height * 2);
    h_east_start: float32 = right_boundary - (tile_height * 2);
    h_east_end: float32 = right_boundary;
    h_center_start: float32 = ((left_boundary + right_boundary) / 2) - (tile_height * 2.5);
    h_center_end: float32 = ((left_boundary + right_boundary) / 2) + (tile_height * 2.5);

    v_north_start: float32 = top_boundary;
    v_north_end: float32 = top_boundary - (tile_height * 2);
    v_south_start: float32 = bot_boundary + (tile_height * 2);
    v_south_end: float32 = bot_boundary;
    v_center_start: float32 = ((bot_boundary + top_boundary) / 2) + (tile_height * 2.5);
    v_center_end: float32 = ((bot_boundary + top_boundary) / 2) - (tile_height * 2.5);

    color := Vector4.{0.7, 0.7, 0, 1};

    if _has_exit(.NORTH_EAST) {
        immediate_quad(
                       .{h_east_start, top_boundary + 2.5},
                       .{h_east_start, top_boundary - 2.5},
                       .{h_east_end, top_boundary - 2.5},
                       .{h_east_end, top_boundary + 2.5}, color);
    }
    if _has_exit(.NORTH) {
        immediate_quad(
                       .{h_center_start, top_boundary + 2.5},
                       .{h_center_start, top_boundary - 2.5},
                       .{h_center_end, top_boundary - 2.5},
                       .{h_center_end, top_boundary + 2.5}, color);
    }
    if _has_exit(.NORTH_WEST) {
        immediate_quad(
                       .{h_west_start, top_boundary + 2.5},
                       .{h_west_start, top_boundary - 2.5},
                       .{h_west_end, top_boundary - 2.5},
                       .{h_west_end, top_boundary + 2.5}, color);
    }
    if _has_exit(.SOUTH_EAST) {
        immediate_quad(
                       .{h_east_start, bot_boundary + 2.5},
                       .{h_east_start, bot_boundary - 2.5},
                       .{h_east_end, bot_boundary - 2.5},
                       .{h_east_end, bot_boundary + 2.5}, color);
    }
    if _has_exit(.SOUTH) {
        immediate_quad(
                       .{h_center_start, bot_boundary + 2.5},
                       .{h_center_start, bot_boundary - 2.5},
                       .{h_center_end, bot_boundary - 2.5},
                       .{h_center_end, bot_boundary + 2.5}, color);
    }
    if _has_exit(.SOUTH_WEST) {
        immediate_quad(
                       .{h_west_start, bot_boundary + 2.5},
                       .{h_west_start, bot_boundary - 2.5},
                       .{h_west_end, bot_boundary - 2.5},
                       .{h_west_end, bot_boundary + 2.5}, color);
    }
    if _has_exit(.EAST_SOUTH) {
        immediate_quad(
                       .{right_boundary - 2.5, v_south_start},
                       .{right_boundary - 2.5, v_south_end},
                       .{right_boundary + 2.5, v_south_end},
                       .{right_boundary + 2.5, v_south_start},
                       color);
    }
    if _has_exit(.EAST) {
        immediate_quad(
                       .{right_boundary - 2.5, v_center_start},
                       .{right_boundary - 2.5, v_center_end},
                       .{right_boundary + 2.5, v_center_end},
                       .{right_boundary + 2.5, v_center_start},
                       color);
    }
    if _has_exit(.EAST_NORTH) {
        immediate_quad(
                       .{right_boundary - 2.5, v_north_start},
                       .{right_boundary - 2.5, v_north_end},
                       .{right_boundary + 2.5, v_north_end},
                       .{right_boundary + 2.5, v_north_start},
                       color);
    }
    if _has_exit(.WEST_SOUTH) {
        immediate_quad(
                       .{left_boundary - 2.5, v_south_start},
                       .{left_boundary - 2.5, v_south_end},
                       .{left_boundary + 2.5, v_south_end},
                       .{left_boundary + 2.5, v_south_start},
                       color);
    }
    if _has_exit(.WEST) {
        immediate_quad(
                       .{left_boundary - 2.5, v_center_start},
                       .{left_boundary - 2.5, v_center_end},
                       .{left_boundary + 2.5, v_center_end},
                       .{left_boundary + 2.5, v_center_start},
                       color);
    }
    if _has_exit(.WEST_NORTH) {
        immediate_quad(
                       .{left_boundary - 2.5, v_north_start},
                       .{left_boundary - 2.5, v_north_end},
                       .{left_boundary + 2.5, v_north_end},
                       .{left_boundary + 2.5, v_north_start},
                       color);
    }
}

render_boundaries_from_cell :: (c: Coord) -> float32, float32, float32, float32 {
    if context.game_state == .ROOM_DESIGNER || context.game_state == .MAP_PLACEMENT || context.game_state == .ROOM_EDITOR {
        height := ifx in_game_state(.ROOM_DESIGNER) || in_game_state(.ROOM_EDITOR) then ROOM_HEIGHT else MAP_HEIGHT;
        tile_height, grid_height, left_boundary, right_boundary, bot_boundary, top_boundary := get_tile_ui_data(height);

        left := left_boundary + (tile_height * xx c.x);
        right := left_boundary + (tile_height * (xx c.x + 1));
        bot := bot_boundary + (tile_height * xx c.y);
        top := bot_boundary + (tile_height * (xx c.y + 1));
        return left, right, bot, top;
    } else {
        return 0, 0, 0, 0;
    }
}

render_boundaries_from_rect :: (start: Coord, width: s16, height: s16) -> float32, float32, float32, float32 {
    if context.game_state == .ROOM_DESIGNER || context.game_state == .MAP_PLACEMENT {
        grid_display_height := ifx in_game_state(.ROOM_DESIGNER) then ROOM_HEIGHT else MAP_HEIGHT;
        tile_height, grid_height, left_boundary, right_boundary, bot_boundary, top_boundary := get_tile_ui_data(grid_display_height);

        left := left_boundary + (tile_height * xx start.x);
        right := left_boundary + (tile_height * (xx start.x + width));
        bot := bot_boundary + (tile_height * xx start.y);
        top := bot_boundary + (tile_height * (xx start.y + height));
        return left, right, bot, top;
    } else {
        return 0, 0, 0, 0;
    }
}

// #MAP_PLACEMENT_RENDERING

render_room_and_frame :: (room: *Room, position: Vector2, size: Vector2) {
    frame_sprite := make_sprite(*context.atlas.room_frame_texture);
    render_sprite(*frame_sprite, position, size);
    room_sprite := make_sprite(*room.texture);
    render_sprite(*room_sprite, position, size * 0.4583);
    rune_pos := position - (size / 2) + (.{size.x * 0.18, size.y * 0.1458});
    render_rune(room.rune, rune_pos, size * 0.25, .{1, 1, 1, 1});
}

recalc_display_values :: () {
    for get_window_resizes() {
        update_window(it.window);
        rs := context.render_settings;
        rs.physical.width = it.width;
        rs.physical.height = it.height;
        rs.digital.height = it.height;
        rs.digital.width = cast(s32)((cast(float)rs.digital.height) * (16.0 / 9.0));

        if rs.digital.width > rs.physical.width {
            rs.digital.width = it.width;
            rs.digital.height = cast(s32)((cast(float)rs.digital.width) * (9.0 / 16.0));
        }
        update_map_screen_ui_values();
    }
}

render_gameplay_scene :: () {
    set_render_target(*context.render_settings.gameplay_texture);
    // Set the GL_Nearest flag to remove antialiasing
    GL.glTexParameteri(GL.GL_TEXTURE_2D, GL.GL_TEXTURE_MIN_FILTER, GL.GL_NEAREST);
    GL.glTexParameteri(GL.GL_TEXTURE_2D, GL.GL_TEXTURE_MAG_FILTER, GL.GL_NEAREST);
    if context.debug_mode.on {
        clear_render_target(0.3, 0.1, 0.5, 1);
    } else {
        clear_render_target(0, 0.4, 0.6, 1);
    }
    render_entities();
    draw_int_grid();
    draw_immediate_dots();
    draw_quadtree(context.collision_tree);

    if context.debug_mode.on {
        debug_render_colliders();
    }
    set_render_target(context.render_settings.window);
    set_shader_for_images(*context.render_settings.gameplay_texture);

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

    if context.screen_effects.current_effects & .SHAKE == .SHAKE {
        shake := context.screen_effects.shake_magnitude / 2;

        x := random_get_within_range(-shake.x, shake.x);
        y := random_get_within_range(-shake.y, shake.y);
        shift := Vector2.{x, y};
        for *sv {
            it.* += shift;
        }
    }
    immediate_quad(sv[0], sv[1], sv[2], sv[3], .{1, 1, 1, 1});
    render_floating_text();
    debug_inspector_ui();
}

render_entities :: () {
    for *context.entities {
        if !entity_has_props(it, .RENDERABLE) || entity_has_props(it, .FOREGROUND) continue;
        if it.tag == .SWITCH_BLOCK {
            draw_switch_block(it);
        } else if it.tag == .PLAYER {
            draw_player(it);
        } else if it.tag == .WALL {
            draw_wall(it);
        } else if it.tag == .WATER_NODE_GROUND {
            display_position, _ := cam_relative_pos_extents(it.position, .{});
            immediate_dot(display_position, TILE_SIZE / 2, .{0.6, 0.3, 0, 1});
        } else if it.tag == .WATER_NODE_FALLING {
            display_position, _ := cam_relative_pos_extents(it.position, .{});
            immediate_dot(display_position, TILE_SIZE / 2, .{0.6, 0.3, 0, 1});
        } else {
            draw_one_tile_entity(it);
        }
    }

    for *context.entities {
        if !entity_has_props(it, .RENDERABLE) || !entity_has_props(it, .FOREGROUND) continue;

        if it.tag == .SWITCH_BLOCK {
            draw_switch_block(it);
        } else if it.tag == .PLAYER {
            draw_player(it);
        } else if it.tag == .WALL {
            draw_wall(it);
        } else {
            draw_one_tile_entity(it);
        }
    }
}

draw_entity_collider :: inline (e: *Entity, color: Vector4) {
    p: [4]Vector2;
    pos: Vector2;
    extents: Vector2;
    if entity_has_props(e, .SENSOR) {
        pos, extents = cam_relative_pos_extents(e.position, e.extents);
    } else {
        if e.shape_kind == {
        case .RECTANGLE;
            pos, extents = cam_relative_pos_extents(e.position, e.extents);
        case .CIRCLE;
            pos, extents = cam_relative_pos_extents(e.position, .{e.radius * 2, e.radius * 2});
        }
    }
    half := extents / 2;

    p[0] = rotate(-half, e.rotation) + pos;
    p[1] = rotate(Vector2.{half.x, -half.y}, e.rotation) + pos;
    p[2] = rotate(half, e.rotation) + pos;
    p[3] = rotate(Vector2.{-half.x, half.y}, e.rotation) + pos;
    immediate_quad(p[0], p[1], p[2], p[3], color);
}

debug_render_colliders :: () {
    for *context.entities {
        // if !entity_has_props(it, .SENSOR) continue;
        if it.shape_kind == {
        case .RECTANGLE;
            set_shader_for_color(true);
        case .CIRCLE;
            set_shader_for_images(*context.atlas.collision_circle);
        }
        color := Vector4.{0, 0, 1, 0.3};
        if entity_has_props(it, .SENSOR) color = .{0.98, 0.95, 0.21, 0.3};
        draw_entity_collider(it, color);
    }
}

UV_Rect :: struct {
    min: Vector2;
    max: Vector2;
}

N_Patch_Region :: enum u8 {
    TOP_LEFT;
    TOP;
    TOP_RIGHT;
    LEFT;
    BOT_LEFT;
    RIGHT;
    BOT;
    BOT_RIGHT;
    CENTER;
}

render_npatch_segment :: (region: N_Patch_Region, position: Vector2) #expand {
    uvs: [4]Vector2;
    rect := get_npatch_sprite(region);
    uvs[0] = rect.min;
    uvs[1] = .{rect.max.x, rect.min.y};
    uvs[2] = rect.max;
    uvs[3] = .{rect.min.x, rect.max.y};
    left := position.x - (TILE_SIZE / 4);
    right := position.x + (TILE_SIZE / 4);
    bot := position.y - (TILE_SIZE / 4);
    top := position.y + (TILE_SIZE / 4);

    p: [4]Vector2;
    p[0] = .{left, bot};
    p[1] = .{right, bot};
    p[2] = .{right, top};
    p[3] = .{left, top};

    immediate_quad(p[0], p[1], p[2], p[3], .{1, 1, 1, 1}, uvs[0], uvs[1], uvs[2], uvs[3]);
}

// Made to work with 64x64 textures
get_npatch_sprite :: (region: N_Patch_Region) -> UV_Rect #expand {
    rect: UV_Rect;
    unit :: 1.0 / 4.0;
    left: float;
    right: float;
    top: float;
    bot: float;

    using rect;

    if region == {
    case .TOP_LEFT;
        min = .{0, unit * 2};
        max = .{unit * 2, 1};
    case .TOP;
        min = .{unit, unit * 2};
        max = .{unit * 3, 1};
    case .TOP_RIGHT;
        min = .{unit * 2, unit * 2};
        max = .{unit * 4, 1};
    case .LEFT;
        min = .{0, unit};
        max = .{unit * 2, unit * 3};
    case .CENTER;
        min = .{unit, unit * 1};
        max = .{unit * 3, unit * 3};
    case .RIGHT;
        min = .{unit * 2, unit * 1};
        max = .{unit * 4, unit * 3};
    case .BOT_LEFT;
        min = .{0, 0};
        max = .{unit * 2, unit * 2};
    case .BOT;
        min = .{unit, 0};
        max = .{unit * 3, unit * 2};
    case .BOT_RIGHT;
        min = .{unit * 2, 0};
        max = .{unit * 4, unit * 2};
    }
    return rect;
}
