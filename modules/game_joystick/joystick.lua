local overlay
local keypad
local keypadUpdateEvent
local keypadMousePos = {x=0.5, y=0.5}
local firstStep = true
local moveListener
local releaseListener

function init()
  if not g_platform.isMobile() then return end

  overlay = g_ui.displayUI('joystick')
  keypad = overlay.keypad

  connect(keypad, { onGeometryChange = updateTouchPad, onVisibilityChange = updateTouchPad })

  connect(g_game, {
    onGameStart = onGameStart,
    onGameEnd = onGameEnd 
  })
end

function terminate()
  if not g_platform.isMobile() then return end

  removeEvent(keypadUpdateEvent)
  g_window.setTouchPad({x=0, y=0, width=0, height=0})

  disconnect(keypad, { onGeometryChange = updateTouchPad, onVisibilityChange = updateTouchPad })

  disconnect(g_game, {
    onGameStart = onGameStart,
    onGameEnd = onGameEnd 
  })

  overlay:destroy()
  overlay = nil
  keypadUpdateEvent = nil
end

function hide()
  overlay:hide()
  updateTouchPad()
end

function show()
  overlay:show()
  updateTouchPad()
end

function onGameStart()
  keypad:raise()
  keypad:show()
  overlay.chatButton:show()
  updateTouchPad()
  executeWalk()
end

function onGameEnd()
  removeEvent(keypadUpdateEvent)
  keypad:hide()
  overlay.chatButton:hide()
  updateTouchPad()
end

function addOnJoystickMoveListener(callback, onRelease)
  moveListener = callback
  releaseListener = onRelease
end

-- The finger on the pad belongs to it until lifted (g_window.setTouchPad), so another finger can tap the map and the
-- buttons while walking. The window tells where that finger is.
function updateTouchPad()
  g_window.setTouchPad(keypad:isVisible() and overlay:isVisible() and keypad:getRect() or {x=0, y=0, width=0, height=0})
end

function executeWalk()
  removeEvent(keypadUpdateEvent)
  keypadUpdateEvent = scheduleEvent(executeWalk, 20)

  if not g_window.isTouchPadPressed() then
    if not firstStep and releaseListener then releaseListener() end
    firstStep = true
    if keypad.pointer:getMarginTop() ~= 0 or keypad.pointer:getMarginLeft() ~= 0 then
      keypad.pointer:setMarginTop(0)
      keypad.pointer:setMarginLeft(0)
    end
    return
  end

  local pos = g_window.getTouchPadPosition()
  keypadMousePos = {x=(pos.x - keypad:getX()) / keypad:getWidth(),
                    y=(pos.y - keypad:getY()) / keypad:getHeight()}
  keypadMousePos.x = math.min(1, math.max(0, keypadMousePos.x))
  keypadMousePos.y = math.min(1, math.max(0, keypadMousePos.y))
  local angle = math.atan2(keypadMousePos.x - 0.5, keypadMousePos.y - 0.5)
  local maxTop = math.abs(math.cos(angle)) * keypad:getHeight() / 2
  local marginTop = math.max(-maxTop, math.min(maxTop, (keypadMousePos.y - 0.5) * keypad:getHeight()))
  local maxLeft = math.abs(math.sin(angle)) * keypad:getWidth() / 2
  local marginLeft = math.max(-maxLeft, math.min(maxLeft, (keypadMousePos.x - 0.5) * keypad:getWidth()))
  keypad.pointer:setMarginTop(marginTop)
  keypad.pointer:setMarginLeft(marginLeft)
  local dir

  if keypadMousePos.y < 0.3 and keypadMousePos.x < 0.3 then
    dir = Directions.NorthWest     
  elseif keypadMousePos.y < 0.3 and keypadMousePos.x > 0.7 then
    dir = Directions.NorthEast
  elseif keypadMousePos.y > 0.7 and keypadMousePos.x < 0.3 then
    dir = Directions.SouthWest
  elseif keypadMousePos.y > 0.7 and keypadMousePos.x > 0.7 then
    dir = Directions.SouthEast
  end

  if not dir and (math.abs(keypadMousePos.y - 0.5) > 0.1 or math.abs(keypadMousePos.x - 0.5) > 0.1) then
    if math.abs(keypadMousePos.y - 0.5) > math.abs(keypadMousePos.x - 0.5) then
      if keypadMousePos.y < 0.5 then
        dir = Directions.North
      else
        dir = Directions.South
      end
    else
      if keypadMousePos.x < 0.5 then
        dir = Directions.West
      else
        dir = Directions.East
      end    
    end  
  end

  if dir and moveListener then
    moveListener(dir, firstStep)
    firstStep = false
  end
end

function getPanel()
  return keypad
end

function getChatButton()
  return overlay.chatButton
end
