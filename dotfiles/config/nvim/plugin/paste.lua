-- Repair pastes that arrive with newlines encoded as Ctrl+J key codes.
--
-- tmux runs with extended-keys on (see tmux.conf), which Claude Code needs
-- in the nested HOME popup. Since tmux 3.8, a nested client then re-encodes
-- each pasted newline as a Ctrl+J key (CSI-u \e[106;5u, or the xterm form
-- \e[27;5;106~) and nvim receives those codes as literal text inside the
-- paste. Turn them back into newlines before the paste is inserted.

local codes = { '\27%[106;5u', '\27%[27;5;106~' }

local paste = vim.paste
vim.paste = function(lines, phase)
  local text = table.concat(lines, '\n')
  local fixed = text
  for _, code in ipairs(codes) do
    fixed = fixed:gsub(code, '\n')
  end
  if fixed ~= text then
    lines = vim.split(fixed, '\n', { plain = true })
  end
  return paste(lines, phase)
end
