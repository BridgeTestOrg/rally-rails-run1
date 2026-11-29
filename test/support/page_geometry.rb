# Small DOM measuring helpers shared by the Foundation system tests.
module PageGeometry
  # Bounding box of the first element matching selector, in page coordinates.
  def box(selector)
    page.evaluate_script(<<~JS)&.transform_keys(&:to_sym)
      (function () {
        const el = document.querySelector(#{selector.to_json});
        if (!el) return null;
        const r = el.getBoundingClientRect();
        return { left: r.left + scrollX, top: r.top + scrollY, right: r.right + scrollX,
                 bottom: r.bottom + scrollY, width: r.width, height: r.height };
      })()
    JS
  end

  def computed_style(selector, property)
    page.evaluate_script("getComputedStyle(document.querySelector(#{selector.to_json})).getPropertyValue(#{property.to_json})")
  end

  def page_overflow
    page.evaluate_script("[document.documentElement.scrollWidth, window.innerWidth]")
  end
end
