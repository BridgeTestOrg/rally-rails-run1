require "application_system_test_case"
require "axe-capybara"
require "axe/matchers/be_axe_clean"

class A11yTest < ApplicationSystemTestCase
  include PageGeometry

  FOCUSABLE = "a[href], button, summary, input, select, textarea"

  test "axe finds no violations at 1280 and 390" do
    [ [ 1280, 800 ], [ 390, 844 ] ].each do |width, height|
      resize_viewport(width, height)
      visit root_path

      matcher = Axe::Matchers::BeAxeClean.new
      assert matcher.matches?(page), "axe violations at #{width}px:\n#{matcher.failure_message}"
    end
  end

  test "keyboard tab-through reaches every control with a visible ring and a 44px target" do
    resize_viewport(1280, 800)
    visit root_path

    expected = visible_focusable_ids
    reached = tab_through(expected.size + 5)

    assert_empty expected - reached.map { |r| r["id"] }, "controls never reached by Tab"
    reached.each do |r|
      assert_equal "solid", r["outlineStyle"], "#{r["label"]} focus outline style"
      assert_equal "3px", r["outlineWidth"], "#{r["label"]} focus outline width"
      assert_equal "rgb(37, 99, 235)", r["outlineColor"], "#{r["label"]} focus outline color"
      assert_equal "2px", r["outlineOffset"], "#{r["label"]} focus outline offset"
      assert_operator r["height"], :>=, 44, "#{r["label"]} is shorter than 44px"
    end

    on_green = reached.select { |r| r["onGreen"] }
    refute_empty on_green
    on_green.each { |r| refute_equal "none", r["boxShadow"], "#{r["label"]} lacks the companion ring" }
  end

  test "at 768px and below the nav links are hidden and untabbable but the CTA stays" do
    resize_viewport(390, 844)
    visit root_path

    assert_equal "none", computed_style(".site-nav__links", "display")
    assert_selector ".site-header__cta", text: Rally::Content.get("header.cta")

    reached = tab_through(visible_focusable_ids.size + 5)
    labels = reached.map { |r| r["label"] }
    assert_includes labels, Rally::Content.get("header.cta")
    Rally::Content.get("header.nav").each do |item|
      refute reached.any? { |r| r["className"].include?("site-nav__link") && r["label"] == item["label"] },
        "hidden nav link #{item["label"]} is tabbable"
    end
  end

  test "a busy button shows its spinner, which stops under reduced motion" do
    visit root_path
    inject_busy_button
    assert_equal "rally-spin", computed_style("#busy-probe .btn__spinner", "animation-name")
    refute_equal "none", computed_style("#busy-probe .btn__spinner", "display")

    emulate_reduced_motion
    visit root_path
    inject_busy_button
    assert_equal "none", computed_style("#busy-probe .btn__spinner", "animation-name")
    refute_equal "none", computed_style("#busy-probe .btn__spinner", "display")
  end

  private
    def visible_focusable_ids
      page.evaluate_script(<<~JS)
        (function () {
          const seen = new Set();
          let n = 0;
          return [...document.querySelectorAll(#{FOCUSABLE.to_json})].filter(function (el) {
            const r = el.getBoundingClientRect();
            if (r.width === 0 || r.height === 0 || getComputedStyle(el).visibility === "hidden") return false;
            if (el.tabIndex < 0 || el.disabled) return false;
            if (el.type === "radio") { if (seen.has(el.name)) return false; seen.add(el.name); }
            return true;
          }).map(function (el) {
            if (!el.dataset.tabProbe) el.dataset.tabProbe = "probe-" + (n++);
            return el.dataset.tabProbe;
          });
        })()
      JS
    end

    def tab_through(steps)
      page.execute_script("document.activeElement && document.activeElement.blur(); window.scrollTo(0, 0)")
      steps.times.filter_map do
        page.driver.browser.action.send_keys(:tab).perform
        page.evaluate_script(<<~JS)
          (function () {
            const el = document.activeElement;
            if (!el || el === document.body) return null;
            const target = (el.type === "radio" && el.labels && el.labels[0] && el.getBoundingClientRect().width <= 1) ? el.labels[0] : el;
            const s = getComputedStyle(el);
            return { id: el.dataset.tabProbe || null, label: (el.innerText || el.getAttribute("aria-label") || "").trim(),
                     className: el.className || "", outlineStyle: s.outlineStyle, outlineWidth: s.outlineWidth,
                     outlineColor: s.outlineColor, outlineOffset: s.outlineOffset, boxShadow: s.boxShadow,
                     height: target.getBoundingClientRect().height, onGreen: !!el.closest(".band-court") };
          })()
        JS
      end.uniq { |r| r["id"] || r["label"] }
    end

    def inject_busy_button
      page.execute_script(<<~JS)
        const button = document.createElement("button");
        button.id = "busy-probe";
        button.className = "btn btn--court";
        button.setAttribute("aria-busy", "true");
        button.disabled = true;
        button.innerHTML = '<span class="btn__spinner" aria-hidden="true"></span><span class="btn__label">x</span>';
        document.querySelector("main").appendChild(button);
      JS
    end
end
