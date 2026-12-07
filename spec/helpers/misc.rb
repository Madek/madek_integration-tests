require 'nrepl'
require 'openssl'

module Helpers
  module Misc
    def api_click_on_relation_method(rel_name, method_name)
      wait_until(10){first("[data-relation-name=\"#{rel_name}\"]")}
      find("[data-relation-name=\"#{rel_name}\"]")
        .find('.methods').find('a, button', text: method_name).click
    end

    def login_as_database_user(login: 'adam', password: 'password')
      fill_in 'email-or-login', with: login
      click_on "Anmelden"
      fill_in 'password', with: password
      click_on "Anmelden"
      complete_second_factor_if_required(login)
      expect(page).to have_content('Mein Archiv')
    end

# With TOTP enforced, admins get the setup or the code step after the
    # password. The database is restored for every example, so each example
    # sets TOTP up again; the secret is read from the setup page.
    def complete_second_factor_if_required(login)
      wait_until(10) { page.has_field?('code', wait: 0) || !current_path.start_with?('/auth/') }
      return unless page.has_field?('code', wait: 0)

      @totp_secrets ||= {}
      if page.has_css?('code.totp-secret', wait: 0)
        @totp_secrets[login] = find('code.totp-secret').text
        button = 'Einrichten und anmelden'
      else
        button = 'Bestätigen'
      end
      secret = @totp_secrets.fetch(login) { raise "No TOTP secret known for #{login}" }
      fill_in 'code', with: totp_code(secret, next_totp_step(login))
      click_on button
      wait_until(10) { !current_path.start_with?('/auth/') }
    end

    # a used time step is rejected, so never reuse one within an example
    def next_totp_step(login)
      @totp_last_steps ||= {}
      step = Time.now.to_i / 30
      last = @totp_last_steps[login]
      step = last + 1 if last && step <= last
      sleep 1 until step <= Time.now.to_i / 30 + 1
      @totp_last_steps[login] = step
    end

    def totp_code(secret_base32, step)
      alphabet = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ234567'
      bits = secret_base32.delete(' ').chars.map { |c| alphabet.index(c).to_s(2).rjust(5, '0') }.join
      key = [bits[0, bits.length / 8 * 8]].pack('B*')
      hmac = OpenSSL::HMAC.digest('SHA1', key, [step].pack('Q>'))
      offset = hmac[-1].ord & 0x0f
      format('%06d', (hmac[offset, 4].unpack1('N') & 0x7fffffff) % 1_000_000)
    end

    def enable_uberadmin_mode
      within '.ui-header-user' do
        # A click before the page's JavaScript is ready doesn't open the dropdown.
        5.times do
          break if has_css?('form[action="/session/uberadmin"]', wait: 0)
          find('.dropdown-toggle').click
          break if has_css?('form[action="/session/uberadmin"]', wait: 3)
        end
        within 'form[action="/session/uberadmin"]' do
          click_button 'In Admin-Modus wechseln'
        end
      end
    end

    def api_nrepl(code)
      port = Integer(ENV['API_NREPL_PORT'].presence || 7802)
      _eval_clj_via_nrepl(port, code)
    end

    def extract_uuid(str)
      uuid_regex = /\b[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12}\b/
      str[uuid_regex]
    end

    def autocomplete_and_choose_first(node, text, press_escape: false)
      unless Capybara.javascript_driver == :selenium
        throw 'Autocomplete is only supported in Selenium!'
      end
      # NOTE: mouse interaction does not work/is brittle and is manually tested!
      ac = node.find('.ui-autocomplete-holder')
      input = node.find('.ui-autocomplete-holder input') # needs full selector!
      input.hover
      input.click
      puts 'send_keys'
      input.native.send_keys(text)
      # wait until the first result in the dropdown contains the typed text:
      ac.find('.ui-autocomplete.ui-menu.tt-open .tt-selectable:first-child', text: text)
      # select first entry with keyboard navigation
      input.native.send_keys(:arrow_down)
      input.native.send_keys(:enter)
      # Since for the keywords we prefill n entries in the dropdown as soon as
      # the focus is in the input field, the dropdown is not closed after selection
      # because of the focus is still in the input field. In this case we
      # close the dropdown pressing escape, otherwise it will cover other
      # elements which are covered by the dropdown.
      if press_escape
        input.native.send_keys(:escape)
      end
    end
  end
end

private

def _eval_clj_via_nrepl(port, code)
  repl = Nrepl::Repl.connect(port)
  res = repl.eval code
  res.select{|r| r["ex"].present?}.map{|err| raise err["ex"]} # if failed
  res.map {|o| o['value']}.compact.first # if ok
end
