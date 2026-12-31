-- Makes the car follow the ramps and bridges of the racing kit.
-- d240z is made for flat ground: it always stays level, takes off at the top of every
-- slope, and cannot steer while it does.

local AXLE_DISTANCE = 1.15 -- from the middle of the car, in nodes
local MAX_SLOPE = 0.8 -- steeper ground is an edge to drive off
local MAX_GAP = 0.6 -- how far above the ground the car still counts as on it
local PULL_DOWN = 1 -- nodes/s, keeps the wheels on the ground when driving down
local PITCH_SPEED = 2.5 -- how fast the car tilts, in rad/s

local get_ground_height = mk_racing_kit.get_ground_height
local car = core.registered_entities["d240z:car"]

-- Returns the slope in a horizontal direction and the height of the ground in the
-- middle, or nil if the car is in the air or at an edge
local function get_slope(pos, dir)
    local front = get_ground_height(vector.add(pos, vector.multiply(dir, AXLE_DISTANCE)))
    local back = get_ground_height(vector.subtract(pos, vector.multiply(dir, AXLE_DISTANCE)))
    if not front or not back or pos.y - math.max(front, back) > MAX_GAP then
        return
    end
    local slope = (front - back) / (2 * AXLE_DISTANCE)
    if math.abs(slope) <= MAX_SLOPE then
        return slope, (front + back) / 2
    end
end

local on_step = car.on_step
function car:on_step(dtime, moveresult)
    self.slope_dtime = dtime
    on_step(self, dtime, moveresult)

    local velocity = self.object:get_velocity()
    local speed = velocity and math.hypot(velocity.x, velocity.z) or 0
    if speed < 0.5 or velocity.y > 0.5 then return end
    local dir = vector.new(velocity.x / speed, 0, velocity.z / speed)
    local slope = get_slope(self.object:get_pos(), dir)
    if slope and slope < -0.02 then
        velocity.y = slope * speed - PULL_DOWN
        self.object:set_velocity(velocity)
    end
end

local update_body = car.update_body
function car:update_body(speed, turn_rate)
    update_body(self, speed, turn_rate)
    local object = self.body
    if not object or not object:get_pos() then return end

    local pos = self.object:get_pos()
    local yaw = self.object:get_yaw()
    local slope, height = get_slope(pos, core.yaw_to_dir(yaw))
    -- Curbs are not worth tilting for
    local target = slope and math.abs(slope) > 0.06 and math.atan(slope) or 0
    local pitch = self.shown_pitch or 0
    local step = PITCH_SPEED * (self.slope_dtime or 0)
    pitch = math.max(pitch - step, math.min(pitch + step, target))
    self.shown_pitch = pitch
    if pitch == 0 then return end

    object:set_rotation(vector.new(pitch, yaw, 0))
    if target ~= 0 then
        -- The physical car rests on its highest corner, the visible one on its wheels
        pos.y = height
        object:move_to(pos, true)
        local velocity = self.object:get_velocity()
        velocity.y = slope * speed
        object:set_velocity(velocity)
    end
end
