Collision :: struct {
    normal: Vector2;
    depth: float32;
}

Collision_Mode :: enum {
    SAT;
    AABB;
}

Ray :: struct {
    direction: Vector2;
    max_toi: float32;
    hit: bool;
    hit_point: Vector2;
    hit_handle: Entity_Handle;
}

Interval :: struct {
    min: float32;
    max: float32;
}

Shapecast_Hit :: struct {
    hit_entity: *Entity;
    collision: Collision;
    shape_position_at_toi: Vector2;
    distance_traveled: float;
}

Cascadecast_Hit :: struct {
    hit_entity: *Entity;
    falling_position: Vector2;
    hit_kind: Cascadecast_Hit_Kind;
}

Cascadecast_Hit_Kind :: enum {
    HIT_FALLING_WATER;
    HIT_GROUNDED_WATER;
    HIT_SOLID;
    NO_HIT_FALLING;
    NO_HIT_UH_OH;
}

overlap :: (a: Interval, b: Interval) -> bool, float32 {
    overlaps := a.min <= b.max && b.min <= a.max;
    if !overlaps {
        return false, -1;
    }

    amount: float32 = min(a.max, b.max) - max(a.min, b.min);
    return overlaps, amount;
}

Axis_Interval_Pair :: struct {
    axis: Vector2;
    interval: Interval;
}

Static_Collision_Table :: Table(Entity_Handle, [..]Axis_Interval_Pair, given_hash_function = handle_hash, given_compare_function = handle_compare);
Static_Raycast_Table :: Table(Entity_Handle, [..][2]Vector2, given_hash_function = handle_hash, given_compare_function = handle_compare);
Collision_Hashes :: Table(u64, void);

#add_context static_collision_table: *Static_Collision_Table;
#add_context static_raycast_table: *Static_Raycast_Table;
#add_context collision_hashes: *Collision_Hashes;
#add_context collision_tree: *Quad_Tree_Node(Entity);

entity_edges :: (r: *Entity) -> [4][2]Vector2, bool {
    edges: [4][2]Vector2;

    if r.shape_kind == .RECTANGLE {
        p: [4]Vector2;
        h := r.extents / 2;

        p[0] = rotate(Vector2.{-h.x, -h.y}, r.rotation) + r.position;
        p[1] = rotate(Vector2.{-h.x, h.y}, r.rotation) + r.position;
        p[2] = rotate(Vector2.{h.x, h.y}, r.rotation) + r.position;
        p[3] = rotate(Vector2.{h.x, -h.y}, r.rotation) + r.position;

        edges[0] = .[p[0], p[1]];
        edges[1] = .[p[1], p[2]];
        edges[2] = .[p[2], p[3]];
        edges[3] = .[p[3], p[0]];
        return edges, true;
    }

    return edges, false;
}

init_collision_tables :: () {
    if !context.static_collision_table {
        context.static_collision_table = New(Static_Collision_Table);
    }

    if !context.static_raycast_table {
        context.static_raycast_table = New(Static_Raycast_Table);
    }

    if !context.collision_hashes {
        context.collision_hashes = New(Collision_Hashes);
    }

    if !context.collision_tree {
        context.collision_tree = New(Quad_Tree_Node(Entity));
    }
}

pair_handle_hash :: (a: Entity_Handle, b: Entity_Handle) -> u64 #expand {
    a_hash: u32 = sdbm_hash(*a, 4);
    b_hash: u32 = sdbm_hash(*b, 4);
    upper_hash := ifx a_hash > b_hash then a_hash else b_hash;
    lower_hash := ifx a_hash > b_hash then b_hash else a_hash;
    final_hash := ((cast(u64)upper_hash) << 32) | cast(u64)lower_hash;
    return final_hash;
}

collision_has_been_solved_this_frame :: (a: Entity_Handle, b: Entity_Handle) -> bool {
    hash := pair_handle_hash(a, b);
    if table_contains(context.collision_hashes, hash) {
        return true;
    } else {
        table_set(context.collision_hashes, hash, default_of(void));
        return false;
    }
}

rebuild_static_collision_table :: () {
    table_reset_keeping_memory(context.static_collision_table);
    for *context.entities {
        if it.props & .STATIC == .STATIC {
            ai_pairs: [..]Axis_Interval_Pair;
            // For now just storing X and Y axis for static entities, may eventually support ramps
            ix := project_entity_along_axis(it, Vector2.{1, 0});
            iy := project_entity_along_axis(it, Vector2.{0, 1});
            array_add(*ai_pairs, Axis_Interval_Pair.{axis = Vector2.{1, 0}, interval = ix});
            array_add(*ai_pairs, Axis_Interval_Pair.{axis = Vector2.{0, 1}, interval = iy});
            table_set(context.static_collision_table, it.handle, ai_pairs);
        }
    }
}

dynamic_vs_static_collision_test :: (d: *Entity, s: *Entity, mode := Collision_Mode.SAT) -> Collision, bool {
    collision: Collision;
    if mode == {
    case .AABB;
    case .SAT;
        static_ai_pairs := table_find_pointer(context.static_collision_table, s.handle);
        // print("Fetching cached collision data for handle: %\n", d.handle);
        if static_ai_pairs != null {
            axes: [..]Vector2;
            min_depth: float32 = FLOAT32_MAX;
            axes.allocator = temp;
            store_entity_axes(d, *axes);
            if axes.count > 0 {
                for axes {
                    ia := project_entity_along_axis(d, it);
                    ib := project_entity_along_axis(s, it);
                    overlaps, depth := overlap(ia, ib);
                    if overlaps {
                        if depth < min_depth {
                            min_depth = depth;
                            collision.depth = depth;
                            collision.normal = it;
                        }
                    } else {
                        return collision, false;
                    }
                }
            }

            for static_ai_pairs.* {
                id := project_entity_along_axis(d, it.axis);
                is := it.interval;
                overlaps, depth := overlap(id, is);
                if overlaps {
                    if depth < min_depth {
                        min_depth = depth;
                        collision.depth = depth;
                        collision.normal = it.axis;
                    }
                } else {
                    return collision, false;
                }
            }
        } else {
            print("Tried to collide against missing static entity, skipping!\n");
            return collision, false;
        }
    }

    return collision, true;
}

collision_test :: (a: *Entity, b: *Entity) -> Collision, bool #expand {
    collision: Collision;
    if a.shape_kind == .CIRCLE && b.shape_kind == .CIRCLE {
        dist := distance(a.position, b.position);
        radii := a.radius + b.radius;
        if dist < radii {
            normal := normalize(b.position - a.position);
            depth := radii - dist;
            return Collision.{normal, depth}, true;
        } else {
            return collision, false;
        }
    }
    axes: [..]Vector2;
    axes.allocator = temp;
    // TODO: actually calculate axes instead of just testing x/y here
    array_add(*axes, Vector2.{1, 0});
    array_add(*axes, Vector2.{0, 1});

    min_depth: float32 = FLOAT32_MAX;
    for axes {
        ia := project_entity_along_axis(a, it);
        ib := project_entity_along_axis(b, it);
        overlaps, depth := overlap(ia, ib);
        if overlaps {
            if depth < min_depth {
                min_depth = depth;
                collision.depth = depth;
                collision.normal = it;
            }
        } else {
            return collision, false;
        }
    }
    return collision, true;
}

dynamic_vs_dynamic_collision_test :: (a: *Entity, b: *Entity, mode := Collision_Mode.SAT) -> Collision, bool {
    collision: Collision;
    if a.shape_kind == .CIRCLE && b.shape_kind == .CIRCLE {
        dist := distance(a.position, b.position);
        radii := a.radius + b.radius;
        if dist < radii {
            normal := normalize(b.position - a.position);
            depth := radii - dist;
            return Collision.{normal, depth}, true;
        } else {
            return collision, false;
        }
    }
    if mode == {
    case .AABB;
    case .SAT;
        axes: [..]Vector2;
        axes.allocator = temp;
        store_entity_axes(a, *axes);
        store_entity_axes(b, *axes);

        min_depth: float32 = FLOAT32_MAX;
        for axes {
            ia := project_entity_along_axis(a, it);
            ib := project_entity_along_axis(b, it);
            overlaps, depth := overlap(ia, ib);
            if overlaps {
                if depth < min_depth {
                    min_depth = depth;
                    collision.depth = depth;
                    collision.normal = it;
                }
            } else {
                return collision, false;
            }
        }

        // Just axis alligned, but will support rotation
    }
    return collision, true;
}

circle_cast :: (self: *Entity, origin: Vector2, direction: Vector2, radius: float, step_length: float, query_proc: (*Entity) -> bool, max_steps := 100, debug_display := false) -> Shapecast_Hit, bool {
    shapecast: Shapecast_Hit;

    queried_entities: [..]*Entity;
    queried_entities.allocator = temp;
    array_reserve(*queried_entities, context.collision_tree.capacity * 4);

    for 0..max_steps {
        distance := (cast(float)it) * step_length;
        pos := origin + (distance * direction);

        range := bounding_box_from_circle(pos, radius);
        query_quad_tree_into_dynamic_array(context.collision_tree, range, *queried_entities, query_proc);

        for entity: queried_entities {
            if entity == self continue;
            collision, did_collide := circle_entity_collision_test(pos, radius, entity);
            if debug_display {
                display_position, _ := cam_relative_pos_extents(pos, .{});
                if did_collide {
                    immediate_dot(display_position, radius, .{1, 0, 0, 0.3});
                } else {
                    immediate_dot(display_position, radius, .{0, 1, 0, 0.3});
                }
            }
            if did_collide {
                shapecast.hit_entity = entity;
                shapecast.collision = collision;
                shapecast.shape_position_at_toi = pos;
                shapecast.distance_traveled = distance;
                return shapecast, true;
            }
        }
        array_reset_keeping_memory(*queried_entities);
    }
    return shapecast, false;
}

// Cast-cade, heh heh, currenty assumes the initial direction is horizontal, which is fine for now since water nodes are its only consumer
cascading_circle_cast :: (self: *Entity, origin: Vector2, direction: Vector2, radius: float, step_length: float, query_proc: (*Entity) -> bool, max_steps := 100, max_falling_steps := 100, debug_display := false) -> Cascadecast_Hit {
    cascade_hit: Cascadecast_Hit;

    queried_entities: [..]*Entity;
    queried_entities.allocator = temp;
    array_reserve(*queried_entities, context.collision_tree.capacity * 4);

    vertical_entities: [..]*Entity;
    vertical_entities.allocator = temp;
    array_reserve(*vertical_entities, context.collision_tree.capacity * 4);

    fall_position: Vector2;
    for 0..max_steps {
        distance := (cast(float)it) * step_length;
        pos := origin + (distance * direction);

        range := bounding_box_from_circle(pos, radius);
        query_quad_tree_into_dynamic_array(context.collision_tree, range, *queried_entities, query_proc);

        for entity: queried_entities {
            if entity == self continue;
            collision, did_collide := circle_entity_collision_test(pos, radius, entity);
            if debug_display {
                display_position, _ := cam_relative_pos_extents(pos, .{});
                if did_collide {
                    immediate_dot(display_position, radius, .{1, 0, 0, 0.3});
                } else {
                    immediate_dot(display_position, radius, .{0, 1, 0, 0.3});
                }
            }
            if did_collide {
                cascade_hit.hit_entity = entity;
                if entity.tag == {
                case .WATER_NODE_FALLING;
                    cascade_hit.hit_kind = .HIT_FALLING_WATER;
                case .WATER_NODE_GROUND;
                    cascade_hit.hit_kind = .HIT_GROUNDED_WATER;
                case;
                    cascade_hit.hit_kind = .HIT_SOLID;
                }
                return cascade_hit;
            } else {
                // I think we only need one quick check here for right below the initial shape_cast
                collision_under_cast: bool;

                query_quad_tree_into_dynamic_array(context.collision_tree, range, *vertical_entities, query_proc);

                for vert_entity: context.entities {
                    if vert_entity == self continue;
                    _, vert_did_collide := circle_entity_collision_test(pos - .{0, step_length / 2}, radius, vert_entity);

                    if debug_display {
                        display_position, _ := cam_relative_pos_extents(pos - .{0, step_length / 2}, .{});
                        if vert_did_collide {
                            immediate_dot(display_position, radius, .{0, 0, 1, 0.3});
                        } else {
                            immediate_dot(display_position, radius, .{1, 1, 1, 0.3});
                        }
                    }
                    if vert_did_collide {
                        collision_under_cast = true;
                        break;
                    }
                }
                array_reset_keeping_memory(*vertical_entities);
                if !collision_under_cast {
                    print("No Collision under cast!\n");
                    cascade_hit.falling_position = pos;
                    cascade_hit.hit_kind = .NO_HIT_FALLING;
                    return cascade_hit;
                }
            }
        }
        array_reset_keeping_memory(*queried_entities);
    }
    cascade_hit.hit_kind = .NO_HIT_UH_OH;
    return cascade_hit;
}

circle_entity_collision_test :: (position: Vector2, radius: float, entity: *Entity) -> Collision, bool {
    // @Warning: This is only testing the x and y unit axes
    collision: Collision;

    if entity.shape_kind == {
    case .CIRCLE;
        distance_between := distance(position, entity.position);
        if distance_between < (radius + entity.radius) {
            collision.normal = normalize(entity.position - position);
            collision.depth = (radius + entity.radius) - distance_between;
        } else {
            return collision, false;
        }
    case .RECTANGLE;
        axes: [2]Vector2;
        axes[0] = .{1, 0};
        axes[1] = .{0, 1};
        points := get_entity_rect_points(entity);
        min_depth: float32 = FLOAT32_MAX;

        for axes {
            e_interval := project_points_along_axis(points, it);
            c_interval := project_circle_along_axis(position, radius, it);
            overlaps, depth := overlap(e_interval, c_interval);
            if overlaps {
                if depth < min_depth {
                    min_depth = depth;
                    collision.depth = depth;
                    collision.normal = it;
                }
            } else {
                return collision, false;
            }
        }
    }

    return collision, true;
}

line_intersection_test :: (a: Vector2, b: Vector2, c: Vector2, d: Vector2) -> Vector2, bool {
    o1 := line_orientation(a, b, c);
    o2 := line_orientation(a, b, d);
    o3 := line_orientation(c, d, a);
    o4 := line_orientation(c, d, b);

    // If orientations don't match, we should intersect at some point
    if (o1 != o2 && o3 != o4) {
        a1 := b.y - a.y;
        b1 := a.x - b.x;
        c1 := a1 * a.x + b1 * a.y;

        a2 := d.y - c.y;
        b2 := c.x - d.x;
        c2 := a2 * c.x + b2 * d.y;

        determinant := a1 * b2 - a2 * b1;

        if determinant != 0 {
            p: Vector2;
            p.x = (c1 * b2 - c2 * b1) / determinant;
            p.y = (a1 * c2 - a2 * c1) / determinant;
            // print("RAYCAST HIT! % - %\n", a, b);
            return p, true;
        }
    }

    return Vector2.{}, false;
}

// Slab ray method
ray_aabb_intersection :: (origin: Vector2, direction: Vector2, aabb: Bounding_Box) -> bool, float {
    bb_min := aabb.center - (aabb.extents / 2);
    bb_max := aabb.center + (aabb.extents / 2);

    entry := Vector2.{(bb_min.x - origin.x) / direction.x, (bb_min.y - origin.y) / direction.y};
    exit := Vector2.{(bb_max.x - origin.x) / direction.x, (bb_max.y - origin.y) / direction.y};

    near := max(min(entry.x, exit.x), min(entry.y, exit.y));
    far := min(max(entry.x, exit.x), max(entry.y, exit.y));

    if far < 0 return false, -1; // No hit, aabb_is behind
    if near > far return false, -1; // No hit, miss
    return true, ifx near < 0 then far else near;
}

line_orientation :: (a: Vector2, b: Vector2, c: Vector2) -> s8 {
    val := (b.y - a.y) * (c.x - b.x) - (b.x - a.x) * (c.y - b.y);
    if val == 0 return 0;
    result: s8 = ifx val > 0.0 then cast(s8)1 else cast(s8)2;
    return result;
}

// SAT
project_entity_along_axis :: (r: *Entity, a: Vector2) -> Interval {
    // Minimum and maximum dot products along the axis
    min := FLOAT32_MAX;
    max := -FLOAT32_MAX;
    if r.shape_kind == {
    case .RECTANGLE;
        // Points to test
        p: [4]Vector2;
        h := r.extents / 2;

        p[0] = rotate(-h, r.rotation) + r.position;
        p[1] = rotate(h, r.rotation) + r.position;
        p[2] = rotate(Vector2.{-h.x, h.y}, r.rotation) + r.position;
        p[3] = rotate(Vector2.{h.x, -h.y}, r.rotation) + r.position;

        for p {
            dot := dot_product(it, a);
            min = ifx dot < min then dot else min;
            max = ifx dot > max then dot else max;
        }
    case .CIRCLE;
        min = dot_product(r.position - (r.radius * a), a);
        max = dot_product(r.position + (r.radius * a), a);
    case .CAPSULE;
    }
    return Interval.{min, max};
}

get_entity_rect_points :: (entity: *Entity) -> [4]Vector2 {
    points: [4]Vector2;

    h := entity.extents / 2;
    points[0] = rotate(-h, entity.rotation) + entity.position;
    points[1] = rotate(h, entity.rotation) + entity.position;
    points[2] = rotate(Vector2.{-h.x, h.y}, entity.rotation) + entity.position;
    points[3] = rotate(Vector2.{h.x, -h.y}, entity.rotation) + entity.position;
    return points;
}

project_circle_along_axis :: (position: Vector2, radius: float, axis: Vector2) -> Interval {
    min := dot_product(position - (radius * axis), axis);
    max := dot_product(position + (radius * axis), axis);
    return .{min, max};
}

project_points_along_axis :: (points: []Vector2, axis: Vector2) -> Interval {
    min := FLOAT32_MAX;
    max := -FLOAT32_MAX;
    for points {
        dot := dot_product(it, axis);
        min = ifx dot < min then dot else min;
        max = ifx dot > max then dot else max;
    }
    return .{min, max};
}

store_entity_axes :: (e: *Entity, axes: *[..]Vector2) {
    if e.shape_kind == .CIRCLE || e.shape_kind == .CAPSULE return;
    // Not storing any real axes right now, just adding X/Y
    if axes.count == 0 {
        array_add(axes, Vector2.{1, 0});
        array_add(axes, Vector2.{0, 1});
    }
}
// AABB
static_rectangle_nearest_point :: (p: Vector2, e: *Entity) -> Vector2 {
    min_x, max_x := e.position.x - (e.extents.x / 2), e.position.x + (e.extents.x / 2);
    min_y, max_y := e.position.y - (e.extents.y / 2), e.position.y + (e.extents.y / 2);
    ret: Vector2;
    ret.x = clamp(p.x, min_x, max_x);
    ret.y = clamp(p.y, min_y, max_y);
    return ret;
}

draw_quadtree :: (q: *Quad_Tree_Node(Entity)) {
    if q {
        if q.subdivided {
            for q.children {
                a := *it;
                draw_quadtree(*it);
            }
        }
        p: [4]Vector2;
        using q.bounding_box;
        pos, real_extents := cam_relative_pos_extents(center, extents);
        he := real_extents / 2;
        _: Vector2;
        p[0] = pos + Vector2.{-he.x, he.y};
        p[1] = pos + Vector2.{-he.x, -he.y};
        p[2] = pos + Vector2.{he.x, -he.y};
        p[3] = pos + Vector2.{he.x, he.y};
        thickness := 0.5;
        draw_line(p[0], p[1], thickness = thickness);
        draw_line(p[1], p[2], thickness = thickness);
        draw_line(p[2], p[3], thickness = thickness);
        draw_line(p[3], p[0], thickness = thickness);
    }
}
