require "application_system_test_case"

class LayoutTest < ApplicationSystemTestCase
  include PageGeometry

  WIDTHS = [ 320, 390, 768, 1024, 1280 ].freeze

  test "no sideways scrolling from 320px to 1280px" do
    WIDTHS.each do |width|
      resize_viewport(width, 800)
      visit root_path

      scroll_width, inner_width = page_overflow
      assert_operator scroll_width, :<=, inner_width, "page scrolls sideways at #{width}px"
    end
  end

  test "at 320px no button or segmented-control label breaks mid-word" do
    resize_viewport(320, 800)
    visit root_path

    broken = page.evaluate_script(<<~JS)
      (function () {
        const labels = document.querySelectorAll(".btn__label, [role='radiogroup'] label, .segmented label");
        const broken = [];
        labels.forEach(function (label) {
          if (!label.offsetParent) return;
          const walker = document.createTreeWalker(label, NodeFilter.SHOW_TEXT);
          let node;
          while ((node = walker.nextNode())) {
            const re = /\\S+/g;
            let match;
            while ((match = re.exec(node.data))) {
              const range = document.createRange();
              range.setStart(node, match.index);
              range.setEnd(node, match.index + match[0].length);
              const tops = new Set([...range.getClientRects()].map(r => Math.round(r.top)));
              if (tops.size > 1) broken.push(match[0]);
            }
          }
        });
        return broken;
      })()
    JS

    assert_operator page.evaluate_script("document.querySelectorAll('.btn__label').length"), :>, 0
    assert_empty broken, "labels broken mid-word at 320px: #{broken.inspect}"
  end
end
