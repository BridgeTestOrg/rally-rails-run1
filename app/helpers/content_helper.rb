# View access to content/rally.json. Returns plain strings so ERB escapes them;
# never mark copy html_safe.
module ContentHelper
  def copy(key)
    Rally::Content.get(key)
  end

  def copy_fill(key, **values)
    Rally::Content.fill(Rally::Content.get(key), values)
  end
end
