require 'spec_helper'

# NOTE: UI strings are hardcoded on purpose, working strings are part of test!
# Needs to be updated when translations.csv changes in `webapp`!

GRUMPY_CAT_PATH= File.absolute_path('../api/datalayer/spec/data/images/grumpy_cat.jpg')

feature 'MediaEntry Up- and download.' do

  scenario 'Upload a Media-Entry in the UI and publish it. ' \
    << 'Access the API, follow the links to the corresponding Media-File. ' \
    << 'Download the Media-File via the API in a complete piece and in parts. ' \
    << 'Verify that the downloaded file is identical to the uploaded file.' do
    database.run <<-SQL
      TRUNCATE TABLE
        meta_data,
        zencoder_jobs,
        media_files,
        edit_sessions,
        collections,
        media_entries,
        context_keys
      CASCADE;
    SQL

    visit '/'
    expect(page).to have_content 'Media Archive'
    login_as_database_user
    expect(page).to have_content 'Mein Archiv'

    within('.ui-body-title-actions') do
      find('.button-primary', text: 'Medien importieren').click
    end

    wait_until { current_path == '/my/upload'}

    visit('/my/upload?nojs=1')

    # select file and submit
    within('.app-body') do
      attach_file('media_entry_media_file', GRUMPY_CAT_PATH)
      find("*[type='submit']").click
    end

    # within('#app') do
    #   alert = find('.ui-alert.warning')
    #   expect(alert)
    #     .to have_content 'Dieser Medieneintrag ist noch nicht gesichert!'
    # end
    #
    # click_on 'Speichern'
    #
    # accept_prompt

    visit('/api/browser/index.html')
    api_click_on_relation_method 'media-entries', 'GET'
    within('.modal-footer') { click_on 'GET' }
    api_click_on_relation_method '1', 'GET'
    api_click_on_relation_method 'media-file', 'GET'
    api_click_on_relation_method 'data-stream', 'GET'
    expect(page).to have_content "200 OK"

    # Download via API; the API accepts API tokens, not user passwords
    api_token = SecureRandom.hex(16)
    database[:api_tokens].insert(
      user_id: database[:users].where(login: 'adam').get(:id),
      token_hash: [Digest::SHA256.digest(api_token)].pack('m0'),
      token_part: api_token[0, 5])
    auth = "-H 'Authorization: token #{api_token}'"
    data_stream_path = find('input#url').value
    url = Capybara.app_host + data_stream_path
    buffer = `curl #{auth} #{url}`
    digest_original= Digest::SHA1.file(GRUMPY_CAT_PATH).hexdigest
    digest_download= Digest::SHA1.hexdigest(buffer)
    expect(digest_download).to be== digest_original


    # PARTIAL DL via API
    partial_digest= Digest::SHA1.new
    partial_digest.update `curl -r 0-999 #{auth} #{url}`
    partial_digest.update `curl -r 1000- #{auth} #{url}`
    expect(partial_digest.hexdigest).to be== digest_original
  end
end
